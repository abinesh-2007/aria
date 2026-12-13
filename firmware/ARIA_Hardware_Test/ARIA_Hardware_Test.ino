/*
  ARIA Hardware Component Test Sketch (Standalone — ESP32-C3)
  Tests every hardware peripheral independently without needing the phone app:
    1. GC9A01 240x240 Circular TFT (LovyanGFX): CS=3, RST=21, DC=7, MOSI=6, SCLK=4
    2. INMP441 I2S MEMS Microphone: SCK=0, WS=1, SD=5, L/R=GND
    3. MAX98357A I2S Amplifier (0.5W 8-ohm speaker): BCLK=0, LRCLK=1, DIN=10
    4. BLE Radio Advertising ("ARIA-Orbit-Test")
    5. Wi-Fi 2.4 GHz Passive Scan + ESP32-C3 Heap Diagnostics

  Serial Monitor: 115200 baud
  Commands:
    help         - Show all test commands
    all          - Run TFT + Mic + Safe Speaker + BLE + Wi-Fi sequence
    tft          - Cycle RGBBW bars, circular safe ring, and animated Orbit eyes
    tft_spi20    - Re-init TFT at 20 MHz SPI (use if 40 MHz shows blank/glitches)
    tft_spi40    - Re-init TFT at 40 MHz SPI
    mic          - Capture 2 seconds from INMP441 and print RMS, Peak, Clip%, Rate
    spk          - Play safe low-volume 440 Hz tone (400 ms, 0.5W speaker capped)
    loopback     - Record 4 seconds from mic and play it back on the speaker
    ble          - Verify BLE advertising state
    wifi         - Scan nearby 2.4 GHz Wi-Fi networks
    heap         - Print free heap, min free heap, and largest contiguous block
*/

#include <Arduino.h>
#include <LovyanGFX.hpp>
#include <driver/i2s.h>
#include <BLEDevice.h>
#include <WiFi.h>
#include <math.h>

// ---------------- Pin Configuration (Verified ARIA P14/P15 Pinout) ----------------
static constexpr int8_t PIN_TFT_CS   = 3;
static constexpr int8_t PIN_TFT_RST  = 21;
static constexpr int8_t PIN_TFT_DC   = 7;
static constexpr int8_t PIN_TFT_MOSI = 6;
static constexpr int8_t PIN_TFT_SCLK = 4;

static constexpr int8_t PIN_I2S_BCLK = 0;
static constexpr int8_t PIN_I2S_WS   = 1;
static constexpr int8_t PIN_MIC_SD   = 5;
static constexpr int8_t PIN_AMP_DIN  = 10;

static constexpr uint32_t SAMPLE_RATE_HZ = 16000;
static constexpr float SPK_SAFE_SCALE    = 0.0875f; // 25% vol * 0.35 ceiling (0.5W 8-ohm safe)

// ---------------- LovyanGFX GC9A01 Device ----------------
class TestGc9a01 : public lgfx::LGFX_Device {
  lgfx::Panel_GC9A01 _panel;
  lgfx::Bus_SPI _bus;
public:
  TestGc9a01() {
    auto bcfg = _bus.config();
    bcfg.spi_host   = SPI2_HOST;
    bcfg.spi_mode   = 0;
    bcfg.freq_write = 40000000;
    bcfg.freq_read  = 16000000;
    bcfg.spi_3wire  = true;
    bcfg.use_lock   = true;
    bcfg.dma_channel = SPI_DMA_CH_AUTO;
    bcfg.pin_sclk   = PIN_TFT_SCLK;
    bcfg.pin_mosi   = PIN_TFT_MOSI;
    bcfg.pin_miso   = -1;
    bcfg.pin_dc     = PIN_TFT_DC;
    _bus.config(bcfg);
    _panel.setBus(&_bus);

    auto pcfg = _panel.config();
    pcfg.pin_cs           = PIN_TFT_CS;
    pcfg.pin_rst          = PIN_TFT_RST;
    pcfg.pin_busy         = -1;
    pcfg.panel_width      = 240;
    pcfg.panel_height     = 240;
    pcfg.offset_x         = 0;
    pcfg.offset_y         = 0;
    pcfg.offset_rotation  = 0;
    pcfg.dummy_read_pixel = 8;
    pcfg.dummy_read_bits  = 1;
    pcfg.readable         = false;
    pcfg.invert           = true;
    pcfg.rgb_order        = false;
    pcfg.dlen_16bit       = false;
    pcfg.bus_shared       = false;
    _panel.config(pcfg);
    setPanel(&_panel);
  }

  void setSpiHz(uint32_t hz) {
    auto bcfg = _bus.config();
    bcfg.freq_write = hz;
    _bus.config(bcfg);
    init();
  }
};

TestGc9a01 gTft;
bool gTftOk = false;
bool gBleOk = false;
bool gEyesDemoActive = true;
uint32_t gLastEyeFrameMs = 0;
char gSerialBuf[64] = {0};
size_t gSerialLen = 0;

// ---------------- TFT Tests ----------------
void drawOrbitEyes(float blink, float gazeX) {
  if (!gTftOk) return;
  gTft.startWrite();
  gTft.drawCircle(120, 120, 117, 0x07FF); // Cyan ring
  int16_t eyeH = static_cast<int16_t>(max(4.0f, 36.0f * (1.0f - blink)));
  int16_t gx = static_cast<int16_t>(gazeX * 8.0f);

  // Left & Right eye clear + draw
  gTft.fillRect(48, 80, 60, 80, 0x0000);
  gTft.fillRect(132, 80, 60, 80, 0x0000);
  gTft.fillRoundRect(54, 120 - eyeH, 48, eyeH * 2, 14, 0x07FF);
  gTft.fillRoundRect(138, 120 - eyeH, 48, eyeH * 2, 14, 0x07FF);
  if (eyeH > 12) {
    gTft.fillCircle(78 + gx, 120, 9, 0x0000);
    gTft.fillCircle(162 + gx, 120, 9, 0x0000);
    gTft.fillCircle(82 + gx, 115, 3, 0xFFFF);
    gTft.fillCircle(166 + gx, 115, 3, 0xFFFF);
  }
  gTft.endWrite();
}

void runTftTest() {
  Serial.println(F("[TFT] Running RGBBW + Circular Ring + Orbit Eyes test..."));
  if (!gTftOk) {
    Serial.println(F("[TFT] ERROR: Display init returned false! Check wiring / 3.3V / SPI speed (try 'tft_spi20')."));
    return;
  }
  gEyesDemoActive = false;
  gTft.fillScreen(0x0000);
  gTft.fillRect(20, 65, 40, 60, 0xF800);  // Red
  gTft.fillRect(60, 65, 40, 60, 0x07E0);  // Green
  gTft.fillRect(100, 65, 40, 60, 0x001F); // Blue
  gTft.fillRect(140, 65, 40, 60, 0xFFFF); // White
  gTft.fillRect(180, 65, 40, 60, 0x4208); // Gray
  gTft.drawCircle(120, 120, 118, 0x07FF);
  gTft.setTextDatum(MC_DATUM);
  gTft.setTextColor(0xFFFF, 0x0000);
  gTft.drawString("ARIA TFT TEST OK", 120, 155, 2);
  delay(1500);
  gTft.fillScreen(0x0000);
  gEyesDemoActive = true;
  Serial.println(F("[TFT] Test complete. Animated Orbit eyes active."));
}

// ---------------- INMP441 Microphone Test ----------------
void runMicTest() {
  Serial.println(F("[MIC] Initializing INMP441 (I2S_NUM_0 RX, 32-bit slot, Left channel)..."));
  i2s_config_t cfg = {};
  cfg.mode = static_cast<i2s_mode_t>(I2S_MODE_MASTER | I2S_MODE_RX);
  cfg.sample_rate = SAMPLE_RATE_HZ;
  cfg.bits_per_sample = I2S_BITS_PER_SAMPLE_32BIT;
  cfg.channel_format = I2S_CHANNEL_FMT_ONLY_LEFT;
  cfg.communication_format = I2S_COMM_FORMAT_STAND_I2S;
  cfg.intr_alloc_flags = ESP_INTR_FLAG_LEVEL1;
  cfg.dma_buf_count = 6;
  cfg.dma_buf_len = 320;
  cfg.use_apll = false;

  i2s_pin_config_t pins = {};
  pins.bck_io_num = PIN_I2S_BCLK;
  pins.ws_io_num = PIN_I2S_WS;
  pins.data_out_num = I2S_PIN_NO_CHANGE;
  pins.data_in_num = PIN_MIC_SD;

  if (i2s_driver_install(I2S_NUM_0, &cfg, 0, nullptr) != ESP_OK ||
      i2s_set_pin(I2S_NUM_0, &pins) != ESP_OK) {
    Serial.println(F("[MIC] ERROR: I2S RX driver/pin init failed!"));
    i2s_driver_uninstall(I2S_NUM_0);
    return;
  }

  Serial.println(F("[MIC] Speak into the INMP441 for 2 seconds..."));
  int32_t raw32[320];
  float dcPrevX = 0.0f, dcPrevY = 0.0f;
  uint32_t totalSamples = 0, clipped = 0;
  float peak = 0.0f, rmsSum = 0.0f;
  uint32_t chunks = 0;
  uint32_t t0 = millis();

  while (millis() - t0 < 2000) {
    size_t br = 0;
    if (i2s_read(I2S_NUM_0, raw32, sizeof(raw32), &br, pdMS_TO_TICKS(50)) == ESP_OK && br > 0) {
      size_t n = br / 4;
      double sq = 0.0;
      for (size_t i = 0; i < n; ++i) {
        float x = static_cast<float>(raw32[i] >> 14) * 0.9f;
        float y = x - dcPrevX + 0.995f * dcPrevY;
        dcPrevX = x; dcPrevY = y;
        if (y > 32767.0f) { y = 32767.0f; ++clipped; }
        else if (y < -32768.0f) { y = -32768.0f; ++clipped; }
        float norm = fabsf(y / 32768.0f);
        if (norm > peak) peak = norm;
        sq += static_cast<double>(norm) * static_cast<double>(norm);
      }
      rmsSum += sqrtf(static_cast<float>(sq / n));
      totalSamples += n;
      ++chunks;
    }
  }
  uint32_t elapsed = max<uint32_t>(1, millis() - t0);
  i2s_driver_uninstall(I2S_NUM_0);

  float avgRms = chunks > 0 ? (rmsSum / chunks) : 0.0f;
  float clipPct = totalSamples > 0 ? (100.0f * clipped / totalSamples) : 0.0f;
  uint32_t measRate = static_cast<uint32_t>((static_cast<uint64_t>(totalSamples) * 1000ULL) / elapsed);
  Serial.printf("[MIC] Samples=%lu Rate=%luHz AvgRMS=%.4f Peak=%.4f Clip=%.2f%%\n",
                static_cast<unsigned long>(totalSamples),
                static_cast<unsigned long>(measRate),
                avgRms, peak, clipPct);
}

// ---------------- MAX98357A Safe Speaker Test ----------------
void runSpeakerTest() {
  Serial.println(F("[SPK] Playing safe 440 Hz test tone (400 ms, capped for 0.5W 8-ohm speaker)..."));
  i2s_config_t cfg = {};
  cfg.mode = static_cast<i2s_mode_t>(I2S_MODE_MASTER | I2S_MODE_TX);
  cfg.sample_rate = SAMPLE_RATE_HZ;
  cfg.bits_per_sample = I2S_BITS_PER_SAMPLE_16BIT;
  cfg.channel_format = I2S_CHANNEL_FMT_ONLY_LEFT;
  cfg.communication_format = I2S_COMM_FORMAT_STAND_I2S;
  cfg.intr_alloc_flags = ESP_INTR_FLAG_LEVEL1;
  cfg.dma_buf_count = 6;
  cfg.dma_buf_len = 320;
  cfg.tx_desc_auto_clear = true;

  i2s_pin_config_t pins = {};
  pins.bck_io_num = PIN_I2S_BCLK;
  pins.ws_io_num = PIN_I2S_WS;
  pins.data_out_num = PIN_AMP_DIN;
  pins.data_in_num = I2S_PIN_NO_CHANGE;

  if (i2s_driver_install(I2S_NUM_0, &cfg, 0, nullptr) != ESP_OK ||
      i2s_set_pin(I2S_NUM_0, &pins) != ESP_OK) {
    Serial.println(F("[SPK] ERROR: I2S TX driver/pin init failed!"));
    i2s_driver_uninstall(I2S_NUM_0);
    return;
  }
  i2s_zero_dma_buffer(I2S_NUM_0);

  int16_t chunk[320];
  float phase = 0.0f;
  const float inc = (2.0f * 3.14159265f * 440.0f) / SAMPLE_RATE_HZ;
  const uint32_t totalChunks = 20; // 20 * 20ms = 400 ms

  for (uint32_t c = 0; c < totalChunks; ++c) {
    for (int i = 0; i < 320; ++i) {
      float env = 1.0f;
      if (c == 0) env = static_cast<float>(i) / 320.0f;
      else if (c == totalChunks - 1) env = static_cast<float>(319 - i) / 320.0f;
      float s = sinf(phase) * (32767.0f * SPK_SAFE_SCALE * env);
      chunk[i] = static_cast<int16_t>(s);
      phase += inc;
      if (phase >= 6.2831853f) phase -= 6.2831853f;
    }
    size_t bw = 0;
    i2s_write(I2S_NUM_0, chunk, sizeof(chunk), &bw, pdMS_TO_TICKS(50));
  }
  delay(40);
  i2s_zero_dma_buffer(I2S_NUM_0);
  i2s_driver_uninstall(I2S_NUM_0);
  Serial.println(F("[SPK] Safe tone complete."));
}

// ---------------- 4-Second Mic-to-Speaker Loopback Test ----------------
void runLoopbackTest() {
  constexpr uint32_t kRecSec = 4;
  constexpr size_t kTotalSamples = SAMPLE_RATE_HZ * kRecSec; // 64,000 samples (8-bit = 64,000 B)
  int8_t* recBuf = static_cast<int8_t*>(malloc(kTotalSamples));
  if (!recBuf) {
    Serial.printf("[LOOPBACK] ERROR: malloc(%u) failed! LargestBlock=%lu\n",
                  static_cast<unsigned>(kTotalSamples),
                  static_cast<unsigned long>(ESP.getMaxAllocHeap()));
    return;
  }

  Serial.println(F("[LOOPBACK] Step 1/2: Recording 4 seconds from INMP441... SPEAK NOW!"));
  i2s_config_t rxCfg = {};
  rxCfg.mode = static_cast<i2s_mode_t>(I2S_MODE_MASTER | I2S_MODE_RX);
  rxCfg.sample_rate = SAMPLE_RATE_HZ;
  rxCfg.bits_per_sample = I2S_BITS_PER_SAMPLE_32BIT;
  rxCfg.channel_format = I2S_CHANNEL_FMT_ONLY_LEFT;
  rxCfg.communication_format = I2S_COMM_FORMAT_STAND_I2S;
  rxCfg.intr_alloc_flags = ESP_INTR_FLAG_LEVEL1;
  rxCfg.dma_buf_count = 6;
  rxCfg.dma_buf_len = 320;

  i2s_pin_config_t rxPins = {};
  rxPins.bck_io_num = PIN_I2S_BCLK;
  rxPins.ws_io_num = PIN_I2S_WS;
  rxPins.data_out_num = I2S_PIN_NO_CHANGE;
  rxPins.data_in_num = PIN_MIC_SD;

  if (i2s_driver_install(I2S_NUM_0, &rxCfg, 0, nullptr) != ESP_OK ||
      i2s_set_pin(I2S_NUM_0, &rxPins) != ESP_OK) {
    Serial.println(F("[LOOPBACK] ERROR: I2S RX init failed!"));
    i2s_driver_uninstall(I2S_NUM_0);
    free(recBuf);
    return;
  }

  int32_t raw32[320];
  float dcPrevX = 0.0f, dcPrevY = 0.0f;
  size_t recorded = 0;
  float peak = 0.0f;
  while (recorded < kTotalSamples) {
    size_t br = 0;
    if (i2s_read(I2S_NUM_0, raw32, sizeof(raw32), &br, pdMS_TO_TICKS(50)) == ESP_OK && br > 0) {
      size_t n = min(br / 4, kTotalSamples - recorded);
      for (size_t i = 0; i < n; ++i) {
        float x = static_cast<float>(raw32[i] >> 14) * 0.9f;
        float y = x - dcPrevX + 0.995f * dcPrevY;
        dcPrevX = x; dcPrevY = y;
        if (y > 32767.0f) y = 32767.0f;
        else if (y < -32768.0f) y = -32768.0f;
        float absNorm = fabsf(y / 32768.0f);
        if (absNorm > peak) peak = absNorm;
        recBuf[recorded++] = static_cast<int8_t>(static_cast<int16_t>(y) >> 8);
      }
    }
  }
  i2s_driver_uninstall(I2S_NUM_0);
  Serial.printf("[LOOPBACK] Recorded %u samples (4.0s), Peak=%.3f. Step 2/2: Playing back...\n",
                static_cast<unsigned>(recorded), peak);

  i2s_config_t txCfg = {};
  txCfg.mode = static_cast<i2s_mode_t>(I2S_MODE_MASTER | I2S_MODE_TX);
  txCfg.sample_rate = SAMPLE_RATE_HZ;
  txCfg.bits_per_sample = I2S_BITS_PER_SAMPLE_16BIT;
  txCfg.channel_format = I2S_CHANNEL_FMT_ONLY_LEFT;
  txCfg.communication_format = I2S_COMM_FORMAT_STAND_I2S;
  txCfg.intr_alloc_flags = ESP_INTR_FLAG_LEVEL1;
  txCfg.dma_buf_count = 6;
  txCfg.dma_buf_len = 320;
  txCfg.tx_desc_auto_clear = true;

  i2s_pin_config_t txPins = {};
  txPins.bck_io_num = PIN_I2S_BCLK;
  txPins.ws_io_num = PIN_I2S_WS;
  txPins.data_out_num = PIN_AMP_DIN;
  txPins.data_in_num = I2S_PIN_NO_CHANGE;

  if (i2s_driver_install(I2S_NUM_0, &txCfg, 0, nullptr) != ESP_OK ||
      i2s_set_pin(I2S_NUM_0, &txPins) != ESP_OK) {
    Serial.println(F("[LOOPBACK] ERROR: I2S TX init failed!"));
    i2s_driver_uninstall(I2S_NUM_0);
    free(recBuf);
    return;
  }
  i2s_zero_dma_buffer(I2S_NUM_0);

  int16_t txChunk[320];
  size_t pos = 0;
  // Safe playback ceiling (0.25 total scale for voice loopback on 0.5W 8-ohm speaker)
  constexpr float kLoopbackGain = 0.25f;
  while (pos < recorded) {
    size_t n = min<size_t>(320, recorded - pos);
    for (size_t i = 0; i < n; ++i) {
      int16_t s16 = static_cast<int16_t>(recBuf[pos + i]) << 8;
      txChunk[i] = static_cast<int16_t>(static_cast<float>(s16) * kLoopbackGain);
    }
    size_t bw = 0;
    i2s_write(I2S_NUM_0, txChunk, n * 2, &bw, pdMS_TO_TICKS(50));
    pos += n;
  }
  delay(40);
  i2s_zero_dma_buffer(I2S_NUM_0);
  i2s_driver_uninstall(I2S_NUM_0);
  free(recBuf);
  Serial.println(F("[LOOPBACK] Playback complete!"));
}

// ---------------- BLE & Wi-Fi Tests ----------------
void runWifiScanTest() {
  Serial.println(F("[WIFI] Scanning 2.4 GHz networks..."));
  WiFi.mode(WIFI_STA);
  WiFi.disconnect();
  int n = WiFi.scanNetworks();
  if (n <= 0) {
    Serial.println(F("[WIFI] No networks found (or scan failed)."));
  } else {
    Serial.printf("[WIFI] Found %d networks:\n", n);
    for (int i = 0; i < min(n, 8); ++i) {
      Serial.printf("  %d) %s (RSSI %d dBm)\n", i + 1, WiFi.SSID(i).c_str(), WiFi.RSSI(i));
    }
  }
  WiFi.scanDelete();
}

void printHeap() {
  Serial.printf("[HEAP] Free=%lu MinFree=%lu LargestBlock=%lu\n",
                static_cast<unsigned long>(ESP.getFreeHeap()),
                static_cast<unsigned long>(ESP.getMinFreeHeap()),
                static_cast<unsigned long>(ESP.getMaxAllocHeap()));
}

void printHelp() {
  Serial.println(F("\n=== ARIA Hardware Test Commands ==="));
  Serial.println(F("  all       - Run TFT + Mic + Safe Speaker + BLE + Wi-Fi + Heap"));
  Serial.println(F("  tft       - Test GC9A01 RGBBW bars + Orbit eyes"));
  Serial.println(F("  tft_spi20 - Re-init TFT at 20 MHz SPI"));
  Serial.println(F("  tft_spi40 - Re-init TFT at 40 MHz SPI"));
  Serial.println(F("  mic       - Capture 2s from INMP441 and print RMS/Peak/Rate"));
  Serial.println(F("  spk       - Play safe 440 Hz tone on MAX98357A"));
  Serial.println(F("  loopback  - Record 4s from mic and play it back on speaker"));
  Serial.println(F("  ble       - Print BLE advertising status"));
  Serial.println(F("  wifi      - Scan 2.4 GHz Wi-Fi networks"));
  Serial.println(F("  heap      - Print ESP32-C3 heap stats\n"));
}

void handleCommand(const char* cmd) {
  if (strcmp(cmd, "help") == 0) printHelp();
  else if (strcmp(cmd, "tft") == 0) runTftTest();
  else if (strcmp(cmd, "tft_spi20") == 0) { gTft.setSpiHz(20000000); gTft.fillScreen(0x0000); Serial.println(F("[TFT] SPI=20MHz")); }
  else if (strcmp(cmd, "tft_spi40") == 0) { gTft.setSpiHz(40000000); gTft.fillScreen(0x0000); Serial.println(F("[TFT] SPI=40MHz")); }
  else if (strcmp(cmd, "mic") == 0) runMicTest();
  else if (strcmp(cmd, "spk") == 0) runSpeakerTest();
  else if (strcmp(cmd, "loopback") == 0) runLoopbackTest();
  else if (strcmp(cmd, "ble") == 0) Serial.printf("[BLE] Advertising 'ARIA-Orbit-Test' active=%d\n", gBleOk ? 1 : 0);
  else if (strcmp(cmd, "wifi") == 0) runWifiScanTest();
  else if (strcmp(cmd, "heap") == 0) printHeap();
  else if (strcmp(cmd, "all") == 0) {
    runTftTest();
    runMicTest();
    runSpeakerTest();
    Serial.printf("[BLE] Advertising 'ARIA-Orbit-Test' active=%d\n", gBleOk ? 1 : 0);
    runWifiScanTest();
    printHeap();
  } else {
    Serial.printf("Unknown command '%s'. Type 'help'.\n", cmd);
  }
}

void setup() {
  Serial.begin(115200);
  delay(200);
  Serial.println(F("\nARIA Hardware Component Test Booting..."));

  gTftOk = gTft.init();
  if (gTftOk) {
    gTft.setRotation(0);
    gTft.setColorDepth(16);
    gTft.fillScreen(0x0000);
    Serial.println(F("[TFT] GC9A01 initialized OK."));
  } else {
    Serial.println(F("[TFT] GC9A01 init FAILED."));
  }

  BLEDevice::init("ARIA-Orbit-Test");
  BLEDevice::startAdvertising();
  gBleOk = true;
  Serial.println(F("[BLE] Advertising as 'ARIA-Orbit-Test'."));

  printHelp();
}

void loop() {
  while (Serial.available() > 0) {
    char c = static_cast<char>(Serial.read());
    if (c == '\n' || c == '\r') {
      if (gSerialLen > 0) {
        gSerialBuf[gSerialLen] = '\0';
        handleCommand(gSerialBuf);
        gSerialLen = 0;
      }
    } else if (gSerialLen + 1 < sizeof(gSerialBuf)) {
      gSerialBuf[gSerialLen++] = c;
    }
  }

  uint32_t now = millis();
  if (gTftOk && gEyesDemoActive && (now - gLastEyeFrameMs >= 40)) {
    gLastEyeFrameMs = now;
    float t = static_cast<float>(now) / 1000.0f;
    float cycle = fmodf(t, 4.0f);
    float blink = (cycle > 3.7f) ? sinf(((cycle - 3.7f) / 0.3f) * 3.14159f) : 0.0f;
    float gaze = sinf(t * 1.1f);
    drawOrbitEyes(blink, gaze);
  }
  delay(2);
}
