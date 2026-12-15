"""Publish high-level goals to the reference agent via MQTT."""

import getpass
import json
import os
import re
import threading

import paho.mqtt.client as mqtt

TOPIC_PUBLISH = "wot/agents/bob"


def main():
    broker = os.getenv("MQTT_HOST", "localhost")
    port = int(os.getenv("MQTT_PORT", "1883"))
    user = os.getenv("MQTT_USER", "wot_user")
    password = os.getenv("MQTT_PASSWORD") or getpass.getpass("MQTT password: ")
    if not user or not password:
        raise SystemExit("MQTT username and password are required.")

    connected = threading.Event()
    connection_result = []
    client = mqtt.Client(protocol=mqtt.MQTTv311)
    client.username_pw_set(user, password)

    def on_connect(client, userdata, flags, rc):
        connection_result[:] = [rc]
        connected.set()

    client.on_connect = on_connect
    client.connect(broker, port, 60)
    client.loop_start()
    try:
        if not connected.wait(timeout=10):
            raise SystemExit("MQTT connection timed out.")
        if connection_result[0] != 0:
            raise SystemExit(f"MQTT connection refused (rc={connection_result[0]}).")
        print(f"Connected to {broker}:{port}. Ctrl+C or Ctrl+D to exit.")
        while True:
            goal = input("Enter goal for Bob (e.g. light_on): ").strip()
            if not re.fullmatch(r"[a-z][A-Za-z0-9_]*", goal):
                print("Expected one goal identifier.")
                continue
            if not client.is_connected():
                print("MQTT disconnected; goal not sent.")
                continue
            payload = json.dumps({"goal": goal})
            info = client.publish(TOPIC_PUBLISH, payload, qos=0, retain=False)
            if info.rc != mqtt.MQTT_ERR_SUCCESS:
                print(f"Publish failed (rc={info.rc}).")
                continue
            info.wait_for_publish(timeout=2)
            if info.is_published():
                print(f"Sent: {payload} (not a goal execution receipt).")
            else:
                print("Publication not confirmed by the local client; check MAS logs.")
    except (KeyboardInterrupt, EOFError):
        print("\nClosing MQTT client.")
    finally:
        client.disconnect()
        client.loop_stop()


if __name__ == "__main__":
    main()
