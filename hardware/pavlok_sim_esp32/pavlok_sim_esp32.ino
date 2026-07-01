// Pavlok simulator firmware for ESP32 (Arduino core).
//
// Turns a ~$5 ESP32 dev board into a fake Pavlok that speaks the exact GATT
// contract in lib/device/gatt_profile.dart, so the app's real BLE driver
// (BlePavlokDevice) can be demoed end-to-end with physical hardware:
//
//   service  0000fe60-...  Pavlok simulator
//   fe61 (write)   stimulus commands   [opcode: 0=beep 1=vibe 2=zap, intensity 1-100]
//   fe62 (notify)  telemetry, every 2s [battery 0-100, rssi int8, button 0/1]
//
// On a stimulus write the onboard LED blinks: 1x for beep, 2x for vibe, and a
// 1s solid burn for zap. Wire a buzzer/vibration motor to GPIO 25 for more fun.
//
// Build: Arduino IDE → board "ESP32 Dev Module" → install "ESP32 BLE Arduino"
// (bundled with the core). Flash, open the app, swap pavlokDeviceProvider to
// BlePavlokDevice(), and pair.

#include <BLEDevice.h>
#include <BLEServer.h>
#include <BLEUtils.h>
#include <BLE2902.h>

#define SERVICE_UUID   "0000fe60-0000-1000-8000-00805f9b34fb"
#define STIMULUS_UUID  "0000fe61-0000-1000-8000-00805f9b34fb"
#define TELEMETRY_UUID "0000fe62-0000-1000-8000-00805f9b34fb"

#define LED_PIN    2   // most dev boards' onboard LED
#define ACTUATOR   25  // optional buzzer / vibration motor

BLECharacteristic *telemetryChar;
bool deviceConnected = false;
uint8_t battery = 82;
unsigned long lastTelemetry = 0;

class ServerCallbacks : public BLEServerCallbacks {
  void onConnect(BLEServer *) override { deviceConnected = true; }
  void onDisconnect(BLEServer *server) override {
    deviceConnected = false;
    server->getAdvertising()->start();  // stay discoverable for reconnects
  }
};

void pulse(int times, int onMs) {
  for (int i = 0; i < times; i++) {
    digitalWrite(LED_PIN, HIGH);
    digitalWrite(ACTUATOR, HIGH);
    delay(onMs);
    digitalWrite(LED_PIN, LOW);
    digitalWrite(ACTUATOR, LOW);
    if (i < times - 1) delay(120);
  }
}

class StimulusCallbacks : public BLECharacteristicCallbacks {
  void onWrite(BLECharacteristic *c) override {
    String value = c->getValue();
    if (value.length() < 2) return;
    uint8_t opcode = value[0];
    uint8_t intensity = value[1];  // 1-100; scale actuator PWM here if wired
    Serial.printf("stimulus: opcode=%d intensity=%d%%\n", opcode, intensity);
    switch (opcode) {
      case 0: pulse(1, 150); break;   // beep
      case 1: pulse(2, 150); break;   // vibe
      case 2: pulse(1, 1000); break;  // zap — the long burn
    }
  }
};

void setup() {
  Serial.begin(115200);
  pinMode(LED_PIN, OUTPUT);
  pinMode(ACTUATOR, OUTPUT);

  // Name prefix must match GattProfile.advertisedNamePrefix ("Pavlok").
  BLEDevice::init("Pavlok-Sim");
  BLEServer *server = BLEDevice::createServer();
  server->setCallbacks(new ServerCallbacks());

  BLEService *service = server->createService(SERVICE_UUID);

  BLECharacteristic *stimulusChar = service->createCharacteristic(
      STIMULUS_UUID, BLECharacteristic::PROPERTY_WRITE);
  stimulusChar->setCallbacks(new StimulusCallbacks());

  telemetryChar = service->createCharacteristic(
      TELEMETRY_UUID, BLECharacteristic::PROPERTY_NOTIFY);
  telemetryChar->addDescriptor(new BLE2902());

  service->start();
  BLEAdvertising *advertising = server->getAdvertising();
  advertising->addServiceUUID(SERVICE_UUID);
  advertising->start();
  Serial.println("Pavlok-Sim advertising");
}

void loop() {
  if (deviceConnected && millis() - lastTelemetry > 2000) {
    lastTelemetry = millis();
    if (battery > 5 && (millis() / 2000) % 30 == 0) battery--;
    int8_t rssi = -55;  // the app reads real RSSI phone-side; this is filler
    uint8_t button = digitalRead(0) == LOW ? 1 : 0;  // BOOT button as device button
    uint8_t payload[3] = {battery, (uint8_t)rssi, button};
    telemetryChar->setValue(payload, 3);
    telemetryChar->notify();
  }
  delay(50);
}
