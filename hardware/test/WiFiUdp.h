#pragma once
#include "WiFi.h"
#include <arpa/inet.h>
#include <fcntl.h>
#include <sys/socket.h>
#include <unistd.h>
struct WiFiUDP {
  int fd = -1; sockaddr_in to{}; std::string out, in; size_t at = 0;
  void begin(int) { fd = socket(AF_INET, SOCK_DGRAM, 0); fcntl(fd, F_SETFL, O_NONBLOCK); }   // any free port here: Sprocket has 4711
  void beginPacket(const IPAddress &a, int port) { to.sin_family = AF_INET; to.sin_port = htons(port); inet_pton(AF_INET, a.ip.c_str(), &to.sin_addr); out.clear(); }
  void print(const String &s) { out += s.s; }
  void endPacket() { if (fd >= 0) sendto(fd, out.data(), out.size(), 0, (sockaddr *)&to, sizeof to); }
  int parsePacket() { char b[2000]; long n = recv(fd, b, sizeof b, 0); if (n <= 0) return 0; in.assign(b, n); at = 0; return (int)n; }
  String readStringUntil(char c) { size_t e = in.find(c, at); if (e == std::string::npos) e = in.size(); String r(in.substr(at, e - at)); at = e + 1; return r; }
};
