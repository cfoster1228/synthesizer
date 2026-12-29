#pragma once
#include "Arduino.h"
#define WL_CONNECTED 3
struct IPAddress { std::string ip; bool fromString(const char *s) { ip = s; return true; } };
struct WiFiClass { void begin(const char *, const char *) {} int status() { return WL_CONNECTED; } };
extern WiFiClass WiFi;
