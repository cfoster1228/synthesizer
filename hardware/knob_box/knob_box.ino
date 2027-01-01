// Knob box: four real knobs, one button and a light for Sprocket.
//
// Board: any ESP32 with Wi-Fi, in the Arduino IDE ("ESP32 Dev Module").
// Copy ../secrets.example.h to secrets.h in this folder and fill it in.
//
//   four potentiometers (10 k, linear): outer legs to 3V3 and GND,
//                      middle leg to pins 32, 33, 34 and 35
//   a push button:     between pin 27 and GND
//   a light:           most boards have one on pin 2; it blinks on the beat
//
// (Pins 32 to 39 are the ones that can still measure while Wi-Fi is on.)

#include <WiFi.h>
#include <WiFiUdp.h>
#include "secrets.h"        // WIFI_NAME, WIFI_PASSWORD, SPROCKET_IP

const int PORT = 4711;
const int KNOB_PINS[4] = {32, 33, 34, 35};
const int BUTTON_PIN = 27;
const int LIGHT_PIN = 2;

WiFiUDP udp;
IPAddress sprocket;
float smooth[4], sent[4];
bool pressed = false, running = false;
unsigned long lastHello = 0, lightUntil = 0, buttonAt = 0;

void say(const String &line) {
  udp.beginPacket(sprocket, PORT);
  udp.print(line);
  udp.endPacket();
}

void setup() {
  Serial.begin(115200);
  pinMode(BUTTON_PIN, INPUT_PULLUP);
  pinMode(LIGHT_PIN, OUTPUT);
  sprocket.fromString(SPROCKET_IP);
  WiFi.begin(WIFI_NAME, WIFI_PASSWORD);
  while (WiFi.status() != WL_CONNECTED) {
    delay(250);
    Serial.print(".");
  }
  Serial.println(" on the Wi-Fi");
  udp.begin(PORT);
  for (int i = 0; i < 4; i++) {
    smooth[i] = analogRead(KNOB_PINS[i]) / 4095.0;
    sent[i] = smooth[i];    // nothing jumps when the box is switched on
  }
}

void loop() {
  unsigned long now = millis();

  // say hello now and then, so Sprocket knows whom to answer
  if (lastHello == 0 || now - lastHello > 5000) {
    lastHello = now;
    say("hello Knob box");
  }

  // knobs: average a little, and only speak up when one has really moved
  for (int i = 0; i < 4; i++) {
    smooth[i] += 0.2 * (analogRead(KNOB_PINS[i]) / 4095.0 - smooth[i]);
    if (fabs(smooth[i] - sent[i]) > 0.008) {
      sent[i] = smooth[i];
      // the ends of a cheap knob never quite reach 0 and 1
      float value = constrain((smooth[i] - 0.01) / 0.98, 0.0, 1.0);
      say("knob " + String(i + 1) + " " + String(value, 3));
    }
  }

  // the button starts and stops the music
  bool down = digitalRead(BUTTON_PIN) == LOW;
  if (down != pressed && now - buttonAt > 30) {
    buttonAt = now;
    pressed = down;
    if (down) say(running ? "stop" : "play");
  }

  // what Sprocket tells us: "beat 0" to "beat 15", "playing 0", "knob 1 0.500 CUTOFF = 800 Hz"
  while (udp.parsePacket() > 0) {
    String line = udp.readStringUntil('\n');
    if (line.startsWith("beat ")) {
      running = true;
      int step = line.substring(5).toInt();
      if (step % 4 == 0) lightUntil = now + 60;
    } else if (line.startsWith("playing 0")) {
      running = false;
    } else if (line.startsWith("knob ")) {
      Serial.println(line);     // a small display could show this
    }
  }
  digitalWrite(LIGHT_PIN, now < lightUntil ? HIGH : LOW);
  delay(8);
}
