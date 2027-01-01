// Fruit keys: seven bananas (or apples, spoons, people) that play Sprocket.
//
// Board: any ESP32 with Wi-Fi, in the Arduino IDE ("ESP32 Dev Module").
// Copy ../secrets.example.h to secrets.h in this folder and fill it in.
//
// One wire from each of these pins into one fruit: 4, 13, 14, 15, 27, 32, 33.
// That is all: the ESP32 feels when somebody touches what a wire leads to.
// Don't touch anything while it starts; it is learning what "nobody" feels like.
//
// The fruits are the seven notes of the key and scale chosen in Sprocket, so
// every banana fits. Run the board from a USB power bank or a computer, with
// nothing else connected: only ever put your fingers on 3 volts.

#include <WiFi.h>
#include <WiFiUdp.h>
#include "secrets.h"        // WIFI_NAME, WIFI_PASSWORD, SPROCKET_IP

const int PORT = 4711;
const int FRUITS = 7;
const int PINS[FRUITS] = {4, 13, 14, 15, 27, 32, 33};

WiFiUDP udp;
IPAddress sprocket;
float quiet[FRUITS];
bool held[FRUITS];
unsigned long lastHello = 0;

void say(const String &line) {
  udp.beginPacket(sprocket, PORT);
  udp.print(line);
  udp.endPacket();
}

void setup() {
  Serial.begin(115200);
  sprocket.fromString(SPROCKET_IP);
  WiFi.begin(WIFI_NAME, WIFI_PASSWORD);
  while (WiFi.status() != WL_CONNECTED) delay(250);
  udp.begin(PORT);
  for (int i = 0; i < FRUITS; i++) {
    long sum = 0;
    for (int k = 0; k < 32; k++) {
      sum += touchRead(PINS[i]);
      delay(3);
    }
    quiet[i] = sum / 32.0;
    held[i] = false;
  }
}

void loop() {
  unsigned long now = millis();
  if (lastHello == 0 || now - lastHello > 5000) {
    lastHello = now;
    say("hello Fruit keys");
  }
  for (int i = 0; i < FRUITS; i++) {
    // on the first ESP32 a touch makes the number smaller, on the S2 and S3 bigger
    float feels = touchRead(PINS[i]) / max(quiet[i], 1.0f);
    float change = feels < 1.0 ? 1.0 / max(feels, 0.01f) : feels;
    if (!held[i] && change > 1.5) {
      held[i] = true;
      float loud = constrain(0.45 + (change - 1.5) * 0.25, 0.45, 1.0);   // a firm grip is louder
      say("step " + String(i + 1) + " " + String(loud, 2));
    } else if (held[i] && change < 1.25) {
      held[i] = false;
      say("step " + String(i + 1) + " 0");
    } else if (!held[i]) {
      quiet[i] += 0.002 * (touchRead(PINS[i]) - quiet[i]);   // fruit dries out
    }
  }
  delay(5);
}
