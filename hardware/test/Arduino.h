// A pretend ESP32, just enough to run the sketches on a computer. The knobs
// turn, the button is pressed and the fruit is touched by themselves; the
// words go out over the real network code to a running Sprocket.
#pragma once
#include <algorithm>
#include <chrono>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <string>
#include <thread>
using std::fabs; using std::max; using std::min;
#define constrain(x, a, b) ((x) < (a) ? (a) : (x) > (b) ? (b) : (x))
#define INPUT_PULLUP 5
#define OUTPUT 3
#define LOW 0
#define HIGH 1

struct String {
  std::string s;
  String(const char *c = "") : s(c) {}
  String(const std::string &c) : s(c) {}
  String(int v) : s(std::to_string(v)) {}
  String(double v, int digits) { char b[40]; snprintf(b, sizeof b, "%.*f", digits, v); s = b; }
  String operator+(const String &o) const { return String(s + o.s); }
  friend String operator+(const char *a, const String &b) { return String(std::string(a) + b.s); }
  bool startsWith(const char *p) const { return s.rfind(p, 0) == 0; }
  String substring(int from) const { return String(s.substr(std::min<size_t>(from, s.size()))); }
  int toInt() const { return atoi(s.c_str()); }
};

inline unsigned long millis() {
  static auto t0 = std::chrono::steady_clock::now();
  return 1000 + (unsigned long)std::chrono::duration_cast<std::chrono::milliseconds>(std::chrono::steady_clock::now() - t0).count();
}
inline void delay(int ms) { std::this_thread::sleep_for(std::chrono::milliseconds(ms)); }
inline void pinMode(int, int) {}
extern int lightChanges;
inline void digitalWrite(int, int v) { static int was = 0; if (v != was) { was = v; lightChanges++; } }
inline int noise(int n) { return rand() % (2 * n + 1) - n; }
// the first knob goes all the way up and down in four seconds; the others only tremble
inline int analogRead(int pin) {
  double t = millis() / 1000.0;
  double v = pin == 32 ? 0.5 - 0.5 * cos(t * 6.2832 / 4.0) : 0.4;
  return constrain((int)(v * 4095) + noise(12), 0, 4095);
}
// pressed for a moment after 3 and after 5 seconds, with a bouncing contact
inline int digitalRead(int) {
  unsigned long t = millis();
  bool down = (t > 3000 && t < 3200) || (t > 5000 && t < 5200);
  if ((t > 3000 && t < 3010) || (t > 3200 && t < 3210)) return rand() % 2;
  return down ? LOW : HIGH;
}
// one fruit after the other, half a second each
inline int touchRead(int pin) {
  static const int PINS[7] = {4, 13, 14, 15, 27, 32, 33};
  unsigned long t = millis();
  for (int i = 0; i < 7; i++)
    if (pin == PINS[i] && t > 2000 && (t - 2000) / 500 % 7 == (unsigned long)i && (t - 2000) % 500 < 300) return 22 + noise(3);
  return 70 + noise(4);
}
struct SerialPort { void begin(int) {} void print(const char *) {} void println(const char *) {} void println(const String &) {} };
extern SerialPort Serial;
