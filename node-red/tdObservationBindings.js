"use strict";
// Supported MQTT binding: exact and wildcard Topic Filters, unambiguous routes.
// This module does not implement full TD validation or JSON-LD processing.
const BROKER = "mqtt://mosquitto:1883";
const GOAL_TOPIC = "wot/agents/bob";
const has = (o,k) => Object.prototype.hasOwnProperty.call(o,k);
const object = v => v !== null && typeof v === "object" && !Array.isArray(v);
const validName = v => typeof v === "string" && /^[a-z][A-Za-z0-9_]*$/.test(v);
// UTF-8 and control-character restrictions of the supported profile.
function validTopicText(v) {
    return typeof v === "string" && v.length > 0 &&
        !/[\u0000-\u001f\u007f]/.test(v) &&
        Buffer.byteLength(v,"utf8") <= 65535 &&
        Buffer.from(v,"utf8").toString("utf8") === v;
}
function validTopicName(v) { return validTopicText(v) && !/[+#]/.test(v); }
function exactTopic(v) {
    return validTopicName(v) && !v.startsWith("$") && v !== GOAL_TOPIC;
}
function validTopicFilter(v) {
    if (!validTopicText(v)) return false;
    const levels = v.split("/");
    return levels.every((level,i) => level === "+" ||
        (level === "#" ? i === levels.length-1 : !/[+#]/.test(level)));
}
// MQTT 3.1.1 §4.7. Match levels literally, preserve empty levels.
function matchesTopic(filter, topic) {
    if (!validTopicFilter(filter) || !validTopicName(topic)) return false;
    if (topic.startsWith("$") && /^[+#]/.test(filter)) return false;
    const f = filter.split("/"), t = topic.split("/");
    for (let i=0; i<f.length; i++) {
        if (f[i] === "#") return true;
        if (i >= t.length || (f[i] !== "+" && f[i] !== t[i])) return false;
    }
    return f.length === t.length;
}
// Determine whether two valid filters can match a common Topic Name.
// No regex expansion or sampling; # is terminal and includes the parent.
function filtersOverlap(left,right) {
    if (!validTopicFilter(left) || !validTopicFilter(right)) return false;
    if ((left.startsWith("$") && /^[+#]/.test(right)) ||
        (right.startsWith("$") && /^[+#]/.test(left))) return false;
    const a=left.split("/"), b=right.split("/");
    for (let i=0; ; i++) {
        if (a[i] === "#" || b[i] === "#") {
            // If the only common name would be the empty string, it is invalid.
            if (i === 1 && (i === a.length || i === b.length) &&
                (a[0] === "" || b[0] === "")) return false;
            return true;
        }
        if (i >= a.length || i >= b.length) return a.length === b.length;
        if (a[i] !== "+" && b[i] !== "+" && a[i] !== b[i]) return false;
    }
}
function supportedFilter(v) {
    return validTopicFilter(v) && !v.startsWith("$") && !matchesTopic(v,GOAL_TOPIC);
}
function qosSupported(v) { return [0,1,2,"0","1","2"].includes(v); }
function hasOp(f,op) { return (Array.isArray(f.op) ? f.op : [f.op]).includes(op); }
function compatibleForm(f,op,category) {
    return object(f) && hasOp(f,op) && f.href === BROKER &&
        f.contentType === "application/json" && f["mqv:controlPacket"] === "subscribe" &&
        supportedFilter(f["mqv:filter"]) && qosSupported(f["mqv:qos"]) &&
        typeof f["mqv:retain"] === "boolean" &&
        (category !== "events" || f["mqv:retain"] === false);
}
function supportedSchema(s) {
    const allowed = ["title","titles","description","descriptions","@type","unit",
        "readOnly","writeOnly","observable","forms","type","enum","minimum","maximum"];
    return object(s) && ["string","integer","number"].includes(s.type) &&
        Object.keys(s).every(k=>allowed.includes(k)) &&
        !(s.type === "string" && (has(s,"minimum") || has(s,"maximum"))) &&
        (!has(s,"minimum") || Number.isFinite(s.minimum)) &&
        (!has(s,"maximum") || Number.isFinite(s.maximum)) &&
        !(has(s,"minimum") && has(s,"maximum") && s.minimum > s.maximum) &&
        (!has(s,"enum") || (Array.isArray(s.enum) && s.enum.length > 0));
}
function acceptsValue(s,v) {
    return (s.type === "string" ? typeof v === "string" :
        s.type === "integer" ? Number.isInteger(v) : typeof v === "number" && Number.isFinite(v)) &&
        (!has(s,"enum") || s.enum.includes(v)) &&
        (!has(s,"minimum") || v >= s.minimum) && (!has(s,"maximum") || v <= s.maximum);
}
function build(registry) {
    if (!object(registry)) throw new Error("TD registry not initialized");
    const candidates = [], rejected = [], actionTopics = new Set();
    // Prevent commands from being interpreted as observations. Count all declared
    // concrete action topics conservatively, even if their Form is unsupported.
    for (const td of Object.values(registry)) {
        if (!object(td) || !object(td.actions)) continue;
        for (const a of Object.values(td.actions)) {
            if (!object(a) || !Array.isArray(a.forms)) continue;
            for (const f of a.forms) if (object(f) && exactTopic(f["mqv:topic"]))
                actionTopics.add(f["mqv:topic"]);
        }
    }
    for (const [thing,td] of Object.entries(registry)) {
        if (!object(td)) continue;
        for (const [category,op] of [["properties","observeproperty"],["events","subscribeevent"]]) {
            if (!object(td[category])) continue;
            for (const [name,a] of Object.entries(td[category])) {
                if (!object(a) || !Array.isArray(a.forms)) continue;
                // Deduplicate identical filters of the same affordance. Distinct
                // overlapping filters are rejected even for the same affordance:
                // a broker may deliver duplicates for overlapping subscriptions.
                const filters = new Set(a.forms.filter(object).filter(f=>has(f,"mqv:filter")).map(f=>f["mqv:filter"]));
                for (const topic of filters) {
                    if (!validTopicFilter(topic)) {
                        rejected.push({topic,thing,name,category,reason:"invalid_topic_filter"});
                        continue;
                    }
                    if (!supportedFilter(topic)) {
                        rejected.push({topic,thing,name,category,reason:"reserved_topic_filter"});
                        continue;
                    }
                    const form = a.forms.find(f=>object(f) && f["mqv:filter"]===topic && compatibleForm(f,op,category));
                    const schema = category === "properties" ? a : a.data;
                    const supported = validName(thing) && validName(name) && !!form && supportedSchema(schema) &&
                        (category !== "properties" || (a.observable === true && a.writeOnly !== true));
                    candidates.push({topic,thing,name,category,tdId:td.id,form,schema,supported});
                }
            }
        }
    }
    const routes = new Map();
    for (const c of candidates) {
        const conflict = candidates.some(other=>other!==c && filtersOverlap(c.topic,other.topic));
        const command = [...actionTopics].some(topic=>matchesTopic(c.topic,topic));
        const reason = conflict ? "ambiguous_affordance" : command ? "action_topic_overlap" :
            !c.supported ? "unsupported_affordance" : null;
        if (reason) rejected.push({topic:c.topic,thing:c.thing,name:c.name,category:c.category,reason});
        else routes.set(c.topic,c);
    }
    return {routes,rejected,subscriptions:[...routes].map(([topic,info])=>({topic,qos:Number(info.form["mqv:qos"])}))};
}
function resolve(plan,topic) {
    if (!exactTopic(topic)) return null;
    let result=null;
    for (const [filter,info] of plan.routes) {
        if (!matchesTopic(filter,topic)) continue;
        if (result !== null) return null;
        result=info;
    }
    return result;
}
module.exports={build,resolve,exactTopic,validTopicName,validTopicFilter,matchesTopic,filtersOverlap,supportedFilter,qosSupported,acceptsValue};
