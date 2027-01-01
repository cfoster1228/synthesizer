#include "WiFi.h"
SerialPort Serial; WiFiClass WiFi; int lightChanges = 0;
void setup(); void loop();
int main(int argc, char **argv) {
  unsigned long until = 1000 + 1000 * (argc > 1 ? atoi(argv[1]) : 8);
  setup();
  while (millis() < until) loop();
  printf("the light changed %d times\n", lightChanges);
}
