/*
 * ARIA_Robot_Reset.ino — Stage R0 Clean Hardware Reset Firmware
 *
 * Minimal, self-contained boot and diagnostic firmware for ESP32-C3.
 * Purpose: Verify flash upload, verification, Serial output, chip revision,
 * heap health, and loop stability before adding any peripherals (TFT, I2S, BLE/Wi-Fi).
 */

#include <Arduino.h>
#include "esp_system.h"

static constexpr const char* kFirmwareVersion = "ARIA-Robot-Reset v0.1.0-R0";
static constexpr uint32_t kSerialBaud = 115200;
static constexpr uint32_t kHeartbeatIntervalMs = 5000;

static unsigned long gLastHeartbeatMs = 0;
static uint32_t gHeartbeatCount = 0;
static String gSerialLine;

static const char* resetReasonToString(esp_reset_reason_t reason) {
  switch (reason) {
    case ESP_RST_UNKNOWN:   return "UNKNOWN";
    case ESP_RST_POWERON:   return "POWERON";
    case ESP_RST_EXT:       return "EXTERNAL_PIN";
    case ESP_RST_SW:        return "SOFTWARE";
    case ESP_RST_PANIC:     return "PANIC";
    case ESP_RST_INT_WDT:   return "INT_WDT";
    case ESP_RST_TASK_WDT:  return "TASK_WDT";
    case ESP_RST_WDT:       return "OTHER_WDT";
    case ESP_RST_DEEPSLEEP: return "DEEPSLEEP";
    case ESP_RST_BROWNOUT:  return "BROWNOUT";
    case ESP_RST_SDIO:      return "SDIO";
    default:                return "OTHER";
  }
}

static void printBootDiagnostics() {
  Serial.println();
  Serial.println("========================================");
  Serial.print("Firmware : ");
  Serial.println(kFirmwareVersion);
  Serial.print("Chip     : ");
  Serial.print(ESP.getChipModel());
  Serial.print(" (rev ");
  Serial.print(ESP.getChipRevision());
  Serial.print(", cores=");
  Serial.print(ESP.getChipCores());
  Serial.println(")");
  Serial.print("CPU Freq : ");
  Serial.print(ESP.getCpuFreqMHz());
  Serial.println(" MHz");
  Serial.print("Flash    : ");
  Serial.print(ESP.getFlashChipSize() / 1024);
  Serial.println(" KB");
  Serial.print("SDK      : ");
  Serial.println(ESP.getSdkVersion());
  Serial.print("Reset    : ");
  Serial.println(resetReasonToString(esp_reset_reason()));
  Serial.print("Heap     : free=");
  Serial.print(ESP.getFreeHeap());
  Serial.print(" min=");
  Serial.print(ESP.getMinFreeHeap());
  Serial.print(" maxAlloc=");
  Serial.println(ESP.getMaxAllocHeap());
  Serial.println("Commands : 'status' | 'heap' | 'ping'");
  Serial.println("========================================");
}

static void handleSerialCommand(const String& cmdRaw) {
  String cmd = cmdRaw;
  cmd.trim();
  cmd.toLowerCase();
  if (cmd.isEmpty()) {
    return;
  }
  if (cmd == "status") {
    printBootDiagnostics();
  } else if (cmd == "heap") {
    Serial.printf("[R0] Heap free=%u min=%u maxAlloc=%u uptime_ms=%lu\n",
                  ESP.getFreeHeap(),
                  ESP.getMinFreeHeap(),
                  ESP.getMaxAllocHeap(),
                  millis());
  } else if (cmd == "ping") {
    Serial.printf("[R0] pong uptime_ms=%lu\n", millis());
  } else {
    Serial.printf("[R0] Unknown command '%s'. Try: status, heap, ping\n", cmd.c_str());
  }
}

void setup() {
  Serial.begin(kSerialBaud);
  const unsigned long waitStart = millis();
  while (!Serial && (millis() - waitStart) < 1500) {
    delay(10);
  }
  delay(200);

  printBootDiagnostics();
  gLastHeartbeatMs = millis();
}

void loop() {
  while (Serial.available() > 0) {
    const char c = static_cast<char>(Serial.read());
    if (c == '\n' || c == '\r') {
      if (!gSerialLine.isEmpty()) {
        handleSerialCommand(gSerialLine);
        gSerialLine = "";
      }
    } else if (gSerialLine.length() < 64) {
      gSerialLine += c;
    }
  }

  const unsigned long now = millis();
  if (now - gLastHeartbeatMs >= kHeartbeatIntervalMs) {
    gLastHeartbeatMs = now;
    gHeartbeatCount++;
    Serial.printf("[R0] alive #%lu | uptime=%lu ms | freeHeap=%u | minHeap=%u\n",
                  static_cast<unsigned long>(gHeartbeatCount),
                  now,
                  ESP.getFreeHeap(),
                  ESP.getMinFreeHeap());
  }

  delay(20);
}
