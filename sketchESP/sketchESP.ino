/*
 * PROJETO: comunicação entre ESP32 e Broker Mosquitto via Thing Description (TD)
 * O consumidor deve identificar a affordance pelo tópico e interpretar o conteúdo conforme o esquema de dados declarado na TD.
*/

#include <WiFi.h>
#include <ArduinoJson.h>
#include <PubSubClient.h>

#include "secrets.h"
constexpr int mqttPort = 1883;

/* Tópicos MQTT */
const char* mqttClientID          = "device_01";
const char* mqttTopicPubSensor    = "wot/device_01/properties/illuminance";
const char* mqttTopicPubLed       = "wot/device_01/properties/ledState";
const char* mqttTopicSubLed       = "wot/device_01/actions/setLed";
const char* mqttTopicPubEventLow  = "wot/device_01/events/lowIlluminance";
const char* mqttTopicPubEventHigh = "wot/device_01/events/highIlluminance";

/* Objetos globais */
WiFiClient espClient;
PubSubClient client(espClient);

/* Constantes e variáveis globais */
constexpr uint8_t LED_PIN = 2;
constexpr unsigned long SENSOR_INTERVAL = 10000UL;
constexpr int LOW_ILLUMINANCE_LIMIT  = 100;
constexpr int HIGH_ILLUMINANCE_LIMIT = 800;

unsigned long lastPubMQTT = 0;
int illuminanceLux = 0;
bool hasIlluminanceReading = false;

enum class LightZone : uint8_t {
  UNKNOWN,
  LOW_ILLUMINANCE,
  NORMAL_ILLUMINANCE,
  HIGH_ILLUMINANCE
};

LightZone currentLightZone = LightZone::UNKNOWN;

/* Protótipos */
void connectWiFi();
void connectBroker();
void checkConnections();
void callback(char* topic, byte* payload, unsigned int length);
void checkSensors();
LightZone classifyIlluminance(int value);
void processIlluminanceState(int value);
void publishIlluminanceEvent(const char* topic, int value);
void publishIlluminance();
void publishLedState();
void pubMQTT();

/* Conexão WiFi */
void connectWiFi() {
  if (WiFi.status() == WL_CONNECTED) {
    return;
  } else {
    Serial.print("Conectando à Rede WiFi");
    WiFi.begin(ssid, password);

    while (WiFi.status() != WL_CONNECTED) {
      delay(100);
      Serial.print(".");
    }

    Serial.println("\n- WIFI CONECTADO");
    Serial.print("Rede: ");
    Serial.println(ssid);
    Serial.print("IP: ");
    Serial.println(WiFi.localIP());
  }
}

/* Conexão Broker MQTT */
void connectBroker() {
  while (!client.connected()) {
    Serial.println("Conectando ao Broker MQTT...");
    if (client.connect(mqttClientID, mqttUser, mqttPassword)) {
      Serial.println("- BROKER CONECTADO");
      client.subscribe(mqttTopicSubLed, 1); // QoS 1
      publishLedState();
    } else {
      Serial.print("Falha na conexão com o Broker - Estado: ");
      Serial.println(client.state());
      delay(2000);
    }
  }
}

void checkConnections() {
  if (WiFi.status() != WL_CONNECTED) {
    connectWiFi();
  }
  if (!client.connected()) {
    connectBroker();
  }
}

/* Callback MQTT para atuação no LED */
void callback(char* topic, byte* payload, unsigned int length) {
  if (strcmp(topic, mqttTopicSubLed) != 0) {
    Serial.println("[MQTT] Tópico não reconhecido.");
    return;
  }

  JsonDocument doc;
  DeserializationError error = deserializeJson(doc, payload, length);

  if (error) {
    Serial.print("[JSON] Payload inválido: ");
    Serial.println(error.c_str());
    return;
  }

  if (!doc.is<const char*>()) {
    Serial.println("[Ação] Tipo inválido. Esperada uma string JSON.");
    return;
  }

  const char* command = doc.as<const char*>();
  bool requestedState;

  if (strcmp(command, "on") == 0) {
    requestedState = true;
  } else if (strcmp(command, "off") == 0) {
    requestedState = false;
  } else {
    Serial.print("[Ação] Valor não permitido: ");
    Serial.println(command);
    return;
  }

  // Executa a ação e publica imediatamente o novo estado
  digitalWrite(LED_PIN, requestedState ? HIGH : LOW);
  publishLedState();
}

LightZone classifyIlluminance(int value) {
  if (value < LOW_ILLUMINANCE_LIMIT)  return LightZone::LOW_ILLUMINANCE;
  if (value > HIGH_ILLUMINANCE_LIMIT) return LightZone::HIGH_ILLUMINANCE;
  return LightZone::NORMAL_ILLUMINANCE;
}

void checkSensors() {
  // Simulação da leitura do sensor (0 a 1000 lx)
  illuminanceLux = random(0, 1001);
  hasIlluminanceReading = true;

  Serial.print("[Sensor] Iluminância: ");
  Serial.print(illuminanceLux);
  Serial.println(" lx");

  // Publica sensor e estado do LED juntos
  pubMQTT();

  // Verifica transição de zona para disparo de eventos
  processIlluminanceState(illuminanceLux);
}

void processIlluminanceState(int value) {
  const LightZone newZone = classifyIlluminance(value);

  if (newZone == currentLightZone) {
    return;
  }

  Serial.println("[Estado] Transição de iluminância detectada.");
  currentLightZone = newZone;

  switch (newZone) {
    case LightZone::LOW_ILLUMINANCE:
      Serial.println("[Estado] LOW_ILLUMINANCE");
      publishIlluminanceEvent(mqttTopicPubEventLow, value);
      break;

    case LightZone::NORMAL_ILLUMINANCE:
      Serial.println("[Estado] NORMAL_ILLUMINANCE");
      break;

    case LightZone::HIGH_ILLUMINANCE:
      Serial.println("[Estado] HIGH_ILLUMINANCE");
      publishIlluminanceEvent(mqttTopicPubEventHigh, value);
      break;

    case LightZone::UNKNOWN:
      break;
  }
}

void publishIlluminanceEvent(const char* topic, int value) {
  char payload[16];
  snprintf(payload, sizeof(payload), "%d", value);

  if (client.publish(topic, payload, false)) {
    Serial.print("[Evento] Tópico: ");
    Serial.print(topic);
    Serial.print(" | Payload: ");
    Serial.println(payload);
  } else {
    Serial.println("[Evento] Falha ao publicar a notificação.");
  }
}

void publishIlluminance() {
  if (!hasIlluminanceReading) {
    return;
  }

  char payload[16];
  snprintf(payload, sizeof(payload), "%d", illuminanceLux);

  if (client.publish(mqttTopicPubSensor, payload, true)) {
    Serial.print("[MQTT] ");
    Serial.print(mqttTopicPubSensor);
    Serial.print(" -> ");
    Serial.print(payload);
    Serial.println(" lx");
  } else {
    Serial.println("[MQTT] Falha ao publicar a iluminância.");
  }
}

void publishLedState() {
  const bool ledReading = digitalRead(LED_PIN);
  const char* statusPayload = ledReading ? "\"on\"" : "\"off\"";

  if (client.publish(mqttTopicPubLed, statusPayload, true)) {
    Serial.print("[MQTT] ");
    Serial.print(mqttTopicPubLed);
    Serial.print(" -> ");
    Serial.println(statusPayload);
  } else {
    Serial.println("[MQTT] Falha ao publicar o estado do LED.");
  }
}

/* Publicação periódica unificada (a cada 10s) */
void pubMQTT() {
  publishIlluminance();
  publishLedState();
}

void setup() {
  Serial.begin(115200);
  pinMode(LED_PIN, OUTPUT);
  digitalWrite(LED_PIN, LOW);

  randomSeed(esp_random());

  // Configuração única do cliente MQTT
  client.setServer(mqttServer, mqttPort);
  client.setCallback(callback);

  connectWiFi();
  connectBroker();

  Serial.println("[Sistema] Inicialização concluída.");
}

void loop() {
  checkConnections();
  client.loop();

  if ((millis() - lastPubMQTT) >= SENSOR_INTERVAL) {
    lastPubMQTT = millis();
    checkSensors();
  }
}
