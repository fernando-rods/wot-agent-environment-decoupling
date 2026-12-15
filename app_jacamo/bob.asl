/* Agent Bob — Goal-oriented WoT interaction */

/* Kprior: domain knowledge (not concrete Thing interfaces). */
goal_action_type(light_on, "https://example.org/wot/room#SetLightState", on).
goal_action_type(light_off, "https://example.org/wot/room#SetLightState", off).
goal_property_type(light_on, "https://example.org/wot/room#LightState", on).
goal_property_type(light_off, "https://example.org/wot/room#LightState", off).

/* Operational status, not domain knowledge. */
discovery_status(pending).

/* Rules: properties, candidate actions and verification. */
// Consult the current observable state of a discovered property. It may be stale.
property_value(T,P,V) :- td_property(T,P) & wot::property_state(T,P,V).

candidate_action(G,T,A,V) :- goal_action_type(G,Type,V) & td_action(T,A) & td_action_semantic_type(T,A,Type) & td_action_input_type(T,A,string) & td_action_input_value(T,A,V).

// This first domain supports string-valued state properties and enum restrictions.
property_accepts(T,P,V) :- td_property_enum_value(T,P,V).
property_accepts(T,P,V) :- td_property_data_type(T,P,string) & not td_property_has_enum(T,P).

goal_observation(G,T,P,V) :- goal_property_type(G,Type,V) & td_property(T,P) & td_property_data_type(T,P,string) & td_property_semantic_type(T,P,Type) & property_accepts(T,P,V).

// Action candidates and observation candidates are independent.
// A shared domain context is assumed for this single-room environment.

/* Initialization: discover, then wait for goals supplied by the application. */
!start.

+!start : true
    <- .print("Bob is running");
       !discover_environment(10).

/* Discovery is a startup snapshot, not a dynamic refresh. */
+!discover_environment(N) : true
    <- !fetch_catalog(N);
       !interpret_catalog;
       !add_catalog.

@set_status[atomic]
+!set_discovery_status(S) : true
    <- .abolish(discovery_status(_));
       +discovery_status(S);
       .print("Discovery status: ", S).

+!fetch_catalog(N) : true
    <- wot::discoverTDs(Raw);
       +td_catalog(Raw);
       !set_discovery_status(catalog_received).

-!fetch_catalog(N) : N > 1
    <- .wait(2000);
       M = N - 1;
       !fetch_catalog(M).

-!fetch_catalog(N) : N <= 1
    <- !set_discovery_status(catalog_access_failed).

+!interpret_catalog : discovery_status(catalog_received) & td_catalog(Raw)
    <- wot::interpretTDs(Raw,Encoded);
       .term2string(Facts,Encoded);
       +pending_facts(Facts);
       !set_discovery_status(interpreted).

+!interpret_catalog : not discovery_status(catalog_received)
    <- true.

-!interpret_catalog : true
    <- !set_discovery_status(interpretation_failed).

+!add_catalog : discovery_status(interpreted) & pending_facts([])
    <- .abolish(pending_facts(_));
       !set_discovery_status(empty_catalog).

+!add_catalog : discovery_status(interpreted) & pending_facts([F|Rest])
    <- !add_facts([F|Rest]);
       .abolish(pending_facts(_));
       .print("TD facts: ", [F|Rest]);
       +discovery_complete;
       !request_observations.

+!add_catalog : not discovery_status(interpreted)
    <- true.

-!add_catalog : true
    <- .abolish(pending_facts(_));
       !set_discovery_status(catalog_addition_failed).

/* Subscribe only after discovered facts have been incorporated.
   ready = catalog integrated and subscription request accepted, not SUBACK. */
+!request_observations : true
    <- wot::requestObservations(Receipt);
       .print("Observation subscriptions requested: ", Receipt);
       !set_discovery_status(ready).

-!request_observations : true
    <- !set_discovery_status(subscription_request_failed).

+!add_facts([]) : true
    <- .print("TD add complete").

+!add_facts([F|Rest]) : true
    <- +F;
       !add_facts(Rest).

/* Perception: recognized affordances. */
@record_property[atomic]
+wot::property_state(T,P,V) : td_property(T,P)
    <- .abolish(latest_report(T,P,_));
       +latest_report(T,P,V);
       .print("Property updated: ", T, " ", P, " = ", V).

+wot::property_state(T,P,V) : not td_property(T,P) & not discovery_status(ready)
    <- .print("Property received before discovery: ",T, " ", P).

+wot::property_state(T,P,V) : not td_property(T,P) & discovery_status(ready)
    <- .print("Unknown property: ",T, " ", P).

@record_event[atomic]
+wot::event_occurrence(T,E,D) : td_event(T,E)
    <- .abolish(latest_event(T,E,_));
       +latest_event(T,E,D);
       .print("Event updated: ", T, " ", E, " = ", D).

+wot::event_occurrence(T,E,D) : not td_event(T,E)
    <- .print("Unknown event: ", T, " ", E).

/* External high-level goals: one active request at a time. */
// Only admission is atomic; the new intention must allow perception during waits.
@admit_goal[atomic]
+wot::goal_request(G) : not goal_running
    <- +goal_running;
       !!run_goal(G).

+wot::goal_request(G) : goal_running
    <- .print("Goal request rejected: another goal is running: ", G).

+!run_goal(G) : true
    <- !achieve(G);
       -goal_running.

-!run_goal(G) : true
    <- !record_goal_result(G,unexpected_failure);
       -goal_running.

/* A goal result is the last execution outcome, not a current world state. */
+!record_goal_result(G,R) : true
    <- .abolish(goal_result(G,_));
       +goal_result(G,R);
       .print("Goal result: ", G, " = ", R).

+!record_decision(G,D) : true
    <- .abolish(goal_decision(G,_));
       +goal_decision(G,D);
       .print("Decision: ", G, " = ", D).

+!achieve(G) : not goal_property_type(G,_,_)
    <- .abolish(goal_decision(G,_));
       .print("Unknown high-level goal: ", G);
       !record_goal_result(G,unsupported).

+!achieve(G) : goal_property_type(G,_,_) & discovery_status(ready)
    <- .print("High-level goal: ", G);
       .abolish(goal_result(G,_));
       .abolish(goal_decision(G,_));
       .findall(observation(T,P,E), goal_observation(G,T,P,E), Observations);
       !assess_goal(G,Observations).

+!achieve(G) : goal_property_type(G,_,_) & discovery_status(S) & not discovery_status(ready)
    <- .abolish(goal_decision(G,_));
       !record_decision(G,seek_required);
       !record_goal_result(G,S).

/* Determine whether we can evaluate the goal. */
+!assess_goal(G,[]) : true
    <- !record_decision(G,seek_required);
       !record_goal_result(G,no_verification_property).

// OBS: Ta = acting Thing | To = observing Thing
+!assess_goal(G,[observation(To,P,E)]) : true
    <- .print("Goal observation: ", To, " ", P, " expected = ", E);
       !assess_state(G,To,P,E,20).

+!assess_goal(G,[First,Second|Rest]) : true
    <- .print("Multiple verification properties: ", [First,Second|Rest]);
       !record_decision(G,deliberation_required);
       !record_goal_result(G,ambiguous_verification).

/* Evaluate the known state BEFORE deciding whether to act. */
// Current state already satisfies the goal.
+!assess_state(G,To,P,E,N) : property_value(To,P,E)
    <- .print("Current state: ",To, " ", P, " = ", E);
       .print("Expected state: ", E);
       !record_decision(G,no_act);
       .print("Goal already satisfied: ", G);
       !record_goal_result(G,already_satisfied).

// Current state is known but does not satisfy the goal.
+!assess_state(G,To,P,E,N) : property_value(To,P,Current) & not property_value(To,P,E)
    <- .print("Current state: ",To, " ", P, " = ", Current);
       .print("Expected state: ", E);
       .print("Goal not satisfied: ", G);
       .findall(candidate(Ta,A,V),candidate_action(G,Ta,A,V),Candidates);
       !select_action(G,Candidates,To,P,E).

+!assess_state(G,To,P,E,N) : not property_value(To,P,_) & N > 0
    <- .wait(500);
       M = N - 1;
       !assess_state(G,To,P,E,M).

+!assess_state(G,To,P,E,0) : not property_value(To,P,_)
    <- !record_decision(G,seek_required);
       !record_goal_result(G,state_unknown).

/* Select an action independently of the observation Thing. */
+!select_action(G,[],To,P,E) : true
    <- !record_decision(G,seek_required);
       !record_goal_result(G,no_candidate).

+!select_action(G,[candidate(Ta,A,V)],To,P,E) : true
    <- .print("Selected action: ", Ta, " ", A, " ", V);
       .print("Verification property: ", To, " ", P);
       .print("Expected state: ", E);
       !execute_goal_action(G,Ta,A,V,To,P,E).

+!select_action(G,[First,Second|Rest],To,P,E) : true
    <- .print("Multiple suitable actions: ", [First,Second|Rest]);
       !record_decision(G,deliberation_required);
       !record_goal_result(G,ambiguous).

/* Ta is the acting Thing; To is the observing Thing. They may differ. */
+!execute_goal_action(G,Ta,A,V,To,P,E) : property_value(To,P,E)
    <- !record_decision(G,no_act);
       !record_goal_result(G,already_satisfied).

+!execute_goal_action(G,Ta,A,V,To,P,E) : candidate_action(G,Ta,A,V) & goal_observation(G,To,P,E) & property_value(To,P,_) & not property_value(To,P,E)
    <- !record_decision(G,act);
       .term2string(Ta,Ts);
       .term2string(A,As);
       .term2string(V,Vs);
       wot::invokeTD(Ts,As,Vs,Receipt);
       .print("Action accepted: ", Receipt);
       !verify_goal(G,To,P,E,20).

+!execute_goal_action(G,Ta,A,V,To,P,E) : not property_value(To,P,_)
    <- !record_decision(G,seek_required);
       !record_goal_result(G,state_unknown).

-!execute_goal_action(G,Ta,A,V,To,P,E) : true
    <- !record_goal_result(G,action_failed).

/* Verify the selected observation, independently of the acting Thing. */
+!verify_goal(G,To,P,E,N) : property_value(To,P,E)
    <- .print("Goal achieved: ", G);
       !record_goal_result(G,achieved).

+!verify_goal(G,To,P,E,N) : not property_value(To,P,E) & N > 0
    <- .wait(500);
       M = N - 1;
       !verify_goal(G,To,P,E,M).

+!verify_goal(G,To,P,E,0) : not property_value(To,P,E)
    <- !record_goal_result(G,not_confirmed).

{ include("$jacamoJar/templates/common-cartago.asl") }