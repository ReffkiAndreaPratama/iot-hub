// ============================================================
//  ESP32 sensor node -> IOT Hub
//  Kirim bacaan sensor (cahaya + gerak) tiap 10 detik.
//
//  Tidak butuh library tambahan: WiFi + HTTPClient sudah ada
//  di ESP32 core.
//
//  Wiring:
//    LDR  (modul analog) : AO -> GPIO34, VCC 3V3, GND
//    PIR  (HC-SR501)     : OUT -> GPIO27, VCC 5V,  GND
// ============================================================

#include <WiFi.h>
#include <HTTPClient.h>

// ---------- konfigurasi ----------
const char* WIFI_SSID = "ISI_SSID_WIFI";
const char* WIFI_PASS = "ISI_PASSWORD_WIFI";
const char* HUB_URL   = "http://192.168.1.36:8745";  // alamat IOT Hub (lihat /api/info)
const char* SENSOR_ID = "kebun";                     // id sensor di hub.json

const int LDR_PIN = 34;   // sensor cahaya analog
const int PIR_PIN = 27;   // sensor gerak digital
const unsigned long INTERVAL_MS = 10000;

void connectWiFi() {
  WiFi.mode(WIFI_STA);
  WiFi.begin(WIFI_SSID, WIFI_PASS);
  Serial.print("Menyambung ke WiFi");
  unsigned long start = millis();
  while (WiFi.status() != WL_CONNECTED && millis() - start < 20000) {
    delay(500);
    Serial.print(".");
  }
  Serial.println();
  if (WiFi.status() == WL_CONNECTED) {
    Serial.print("Terhubung, IP: ");
    Serial.println(WiFi.localIP());
  } else {
    Serial.println("WiFi gagal, coba lagi nanti");
  }
}

void postReading(int light, int motion) {
  if (WiFi.status() != WL_CONNECTED) connectWiFi();
  if (WiFi.status() != WL_CONNECTED) return;

  HTTPClient http;
  String url = String(HUB_URL) + "/api/sensors/" + SENSOR_ID;
  http.begin(url);
  http.addHeader("Content-Type", "application/json");
  http.setTimeout(5000);

  String body = "{\"light\":" + String(light) + ",\"motion\":" + String(motion) + "}";
  int code = http.POST(body);
  Serial.printf("POST %s -> %d (%s)\n", url.c_str(), code, body.c_str());
  http.end();
}

void setup() {
  Serial.begin(115200);
  pinMode(PIR_PIN, INPUT);
  connectWiFi();
}

void loop() {
  static unsigned long lastPost = 0;
  if (millis() - lastPost >= INTERVAL_MS) {
    lastPost = millis();
    postReading(analogRead(LDR_PIN), digitalRead(PIR_PIN));
  }
  delay(50);
}
