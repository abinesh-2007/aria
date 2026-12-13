/*
  ARIA Standalone Hardware Test Firmware: Voice Echo + All Expressions & Tunes
  - MCU: ESP32-C3
  - Display: 1.28" 240x240 GC9A01 Circular TFT (LovyanGFX)
    CS=3, RST=21, DC=7, MOSI=6, SCLK=4
  - Mic: INMP441 I2S MEMS Microphone
    SCK=0, WS=1, SD=5, L/R=GND
  - Amp: MAX98357A I2S Amplifier + 8-ohm 0.5W Speaker
    BCLK=0, LRCLK=1, DIN=10 (Stereo L=R I2S frames, 0.35f safety cap)

  Workflow:
  1. Boots into Voice Echo mode ("SAY HI / HELLO").
  2. Speak into the INMP441 mic -> TFT reacts and MAX98357A repeats your voice.
  3. Immediately after repeating your voice (or type 'expr' in Serial Monitor),
     cycles through all 12 expressions with each expression's unique tune.
  4. Returns to Voice Echo mode!
*/

#include <Arduino.h>
#include <LovyanGFX.hpp>
#include <driver/i2s.h>
#include <math.h>

// ============================================================================
// Pin Configuration (Matches Verified BoardConfig.h)
// ============================================================================
static constexpr int8_t PIN_TFT_CS   = 3;
static constexpr int8_t PIN_TFT_RST  = 21;
static constexpr int8_t PIN_TFT_DC   = 7;
static constexpr int8_t PIN_TFT_MOSI = 6;
static constexpr int8_t PIN_TFT_SCLK = 4;

static constexpr int8_t PIN_I2S_BCLK = 0;
static constexpr int8_t PIN_I2S_WS   = 1;
static constexpr int8_t PIN_MIC_SD   = 5;
static constexpr int8_t PIN_AMP_DIN  = 10;

// ============================================================================
// Audio & Safety Constants
// ============================================================================
static constexpr uint32_t kSampleRate      = 16000;
static constexpr uint16_t kChunkSamples    = 320;      // 20 ms
static constexpr uint32_t kMaxRecSamples   = 16000 * 2 + 8000; // 2.5 seconds (80 KB)
static constexpr float    kMicGain         = 1.15f;    // Clean speech level
static constexpr float    kSpkSafetyCap    = 0.35f;    // Conservative cap for 0.5W 8-ohm speaker
static constexpr float    kEchoPlaybackGain = 0.85f;   // Scaled inside safety cap

// ============================================================================
// LovyanGFX GC9A01 Driver
// ============================================================================
class AriaTestTft : public lgfx::LGFX_Device {
  lgfx::Panel_GC9A01 _panel;
  lgfx::Bus_SPI      _bus;
public:
  AriaTestTft() {
    {
      auto cfg = _bus.config();
      cfg.spi_host   = SPI2_HOST;
      cfg.spi_mode   = 0;
      cfg.freq_write = 40000000;
      cfg.freq_read  = 16000000;
      cfg.spi_3wire  = true;
      cfg.use_lock   = true;
      cfg.dma_channel = SPI_DMA_CH_AUTO;
      cfg.pin_sclk   = PIN_TFT_SCLK;
      cfg.pin_mosi   = PIN_TFT_MOSI;
      cfg.pin_miso   = -1;
      cfg.pin_dc     = PIN_TFT_DC;
      _bus.config(cfg);
      _panel.setBus(&_bus);
    }
    {
      auto cfg = _panel.config();
      cfg.pin_cs           = PIN_TFT_CS;
      cfg.pin_rst          = PIN_TFT_RST;
      cfg.pin_busy         = -1;
      cfg.panel_width      = 240;
      cfg.panel_height     = 240;
      cfg.offset_x         = 0;
      cfg.offset_y         = 0;
      cfg.offset_rotation  = 0;
      cfg.dummy_read_pixel = 8;
      cfg.dummy_read_bits  = 1;
      cfg.readable         = false;
      cfg.invert           = true;
      cfg.rgb_order        = false;
      cfg.dlen_16bit       = false;
      cfg.bus_shared       = false;
      _panel.config(cfg);
    }
    setPanel(&_panel);
  }
};

static AriaTestTft gTft;
static LGFX_Sprite gFrame(&gTft);
static bool gSpriteOk = false;

// Recorded voice buffer (40,000 * 2 = 80,000 bytes)
static int16_t gRecBuf[kMaxRecSamples];
static uint32_t gRecCount = 0;

static int32_t gRxRaw32[kChunkSamples];
static int16_t gTxStereo[kChunkSamples * 2];

enum class I2sActiveMode : uint8_t { NONE = 0, MIC_RX, SPK_TX };
static I2sActiveMode gI2sMode = I2sActiveMode::NONE;

static float gDcPrevX = 0.0f;
static float gDcPrevY = 0.0f;
static float gNoiseFloor = 0.015f;

// ============================================================================
// I2S Half-Duplex Helpers
// ============================================================================
static void stopI2s() {
  if (gI2sMode != I2sActiveMode::NONE) {
    i2s_zero_dma_buffer(I2S_NUM_0);
    i2s_driver_uninstall(I2S_NUM_0);
    gI2sMode = I2sActiveMode::NONE;
  }
}

static bool startMicI2s() {
  if (gI2sMode == I2sActiveMode::MIC_RX) return true;
  stopI2s();

  i2s_config_t cfg = {};
  cfg.mode                 = static_cast<i2s_mode_t>(I2S_MODE_MASTER | I2S_MODE_RX);
  cfg.sample_rate          = kSampleRate;
  cfg.bits_per_sample      = I2S_BITS_PER_SAMPLE_32BIT;
  cfg.channel_format       = I2S_CHANNEL_FMT_ONLY_LEFT;
  cfg.communication_format = I2S_COMM_FORMAT_STAND_I2S;
  cfg.intr_alloc_flags     = ESP_INTR_FLAG_LEVEL1;
  cfg.dma_buf_count        = 6;
  cfg.dma_buf_len          = kChunkSamples;
  cfg.use_apll             = false;

  i2s_pin_config_t pins = {};
  pins.bck_io_num   = PIN_I2S_BCLK;
  pins.ws_io_num    = PIN_I2S_WS;
  pins.data_out_num = I2S_PIN_NO_CHANGE;
  pins.data_in_num  = PIN_MIC_SD;

  if (i2s_driver_install(I2S_NUM_0, &cfg, 0, nullptr) != ESP_OK) return false;
  if (i2s_set_pin(I2S_NUM_0, &pins) != ESP_OK) {
    i2s_driver_uninstall(I2S_NUM_0);
    return false;
  }
  i2s_zero_dma_buffer(I2S_NUM_0);
  gDcPrevX = 0.0f;
  gDcPrevY = 0.0f;
  gI2sMode = I2sActiveMode::MIC_RX;
  return true;
}

static bool startSpkI2s() {
  if (gI2sMode == I2sActiveMode::SPK_TX) return true;
  stopI2s();

  i2s_config_t cfg = {};
  cfg.mode                 = static_cast<i2s_mode_t>(I2S_MODE_MASTER | I2S_MODE_TX);
  cfg.sample_rate          = kSampleRate;
  cfg.bits_per_sample      = I2S_BITS_PER_SAMPLE_16BIT;
  cfg.channel_format       = I2S_CHANNEL_FMT_RIGHT_LEFT; // Verified stereo L=R for MAX98357A
  cfg.communication_format = I2S_COMM_FORMAT_STAND_I2S;
  cfg.intr_alloc_flags     = ESP_INTR_FLAG_LEVEL1;
  cfg.dma_buf_count        = 6;
  cfg.dma_buf_len          = kChunkSamples;
  cfg.use_apll             = false;
  cfg.tx_desc_auto_clear   = true;

  i2s_pin_config_t pins = {};
  pins.bck_io_num   = PIN_I2S_BCLK;
  pins.ws_io_num    = PIN_I2S_WS;
  pins.data_out_num = PIN_AMP_DIN;
  pins.data_in_num  = I2S_PIN_NO_CHANGE;

  if (i2s_driver_install(I2S_NUM_0, &cfg, 0, nullptr) != ESP_OK) return false;
  if (i2s_set_pin(I2S_NUM_0, &pins) != ESP_OK) {
    i2s_driver_uninstall(I2S_NUM_0);
    return false;
  }
  i2s_zero_dma_buffer(I2S_NUM_0);
  gI2sMode = I2sActiveMode::SPK_TX;
  return true;
}

static bool readMicChunk(int16_t* outMono, float& outRms) {
  size_t bytesRead = 0;
  if (i2s_read(I2S_NUM_0, gRxRaw32, sizeof(gRxRaw32), &bytesRead, pdMS_TO_TICKS(40)) != ESP_OK ||
      bytesRead < sizeof(gRxRaw32)) {
    return false;
  }
  double sumSq = 0.0;
  for (uint16_t i = 0; i < kChunkSamples; ++i) {
    float x = static_cast<float>(gRxRaw32[i] >> 14) * kMicGain;
    float y = x - gDcPrevX + 0.995f * gDcPrevY;
    gDcPrevX = x;
    gDcPrevY = y;
    if (y > 32767.0f) y = 32767.0f;
    if (y < -32768.0f) y = -32768.0f;
    int16_t s = static_cast<int16_t>(y);
    outMono[i] = s;
    float n = static_cast<float>(s) / 32768.0f;
    sumSq += static_cast<double>(n) * static_cast<double>(n);
  }
  outRms = sqrtf(static_cast<float>(sumSq / kChunkSamples));
  return true;
}

// ============================================================================
// Expression Definitions + Tunes
// ============================================================================
struct Note {
  uint16_t freqHz;   // 0 = rest
  uint16_t durMs;
};

struct ExpressionDef {
  const char* name;
  uint16_t primary565;
  uint16_t accent565;
  int8_t eyeOpenL;   // 0..100
  int8_t eyeOpenR;   // 0..100
  int8_t browTilt;   // -30..+30
  int8_t mouthCurve; // -20..+20 (smile/frown)
  uint8_t mouthOpen; // 0..20
  Note tune[5];
  uint8_t noteCount;
};

static const ExpressionDef kExpressions[] = {
  {"NEUTRAL",   0x675E, 0x041F, 85, 85,   0,  6,  2, {{523,110},{659,130}}, 2},
  {"HAPPY",     0x07EC, 0xFFE0, 75, 75,  -8, 18,  8, {{523,90},{659,90},{784,90},{1046,180}}, 4},
  {"EXCITED",   0xFFE0, 0xF81F, 98, 98, -12, 20, 14, {{587,75},{740,75},{880,75},{1175,180}}, 4},
  {"LOVE",      0xF994, 0xFD20, 65, 65,  -5, 16,  5, {{659,130},{784,130},{988,220}}, 3},
  {"PLAYFUL",   0x07FF, 0xF81F, 90, 25, -10, 16,  6, {{659,80},{523,80},{784,90},{880,150}}, 4},
  {"SURPRISED", 0xFFFF, 0x07FF, 100,100,-18,  0, 16, {{440,70},{880,90},{1318,180}}, 3},
  {"THINKING",  0x7D7C, 0xFFE0, 70, 55,  14,  0,  2, {{440,120},{494,120},{440,160}}, 3},
  {"CONFUSED",  0xFD20, 0x07FF, 92, 48,  20, -4,  4, {{494,110},{440,110},{587,160}}, 3},
  {"SLEEPY",    0x5B5F, 0x39E7, 25, 25,   5,  2,  3, {{440,180},{392,180},{330,260}}, 3},
  {"SAD",       0x34BF, 0x19F7, 45, 45,  22,-16,  2, {{494,150},{440,150},{349,260}}, 3},
  {"ANGRY",     0xF800, 0xFB20, 68, 68, -28,-14,  6, {{330,110},{294,110},{220,220}}, 3},
  {"TALKING",   0x675E, 0x07E0, 88, 88,  -4, 10, 14, {{523,80},{659,80},{587,80},{784,140}}, 4},
};
static constexpr size_t kExprCount = sizeof(kExpressions) / sizeof(kExpressions[0]);

// ============================================================================
// Circular TFT Renderer
// ============================================================================
static void drawFace(size_t exprIdx, const char* subtitle, float pulse = 0.0f) {
  const ExpressionDef& e = kExpressions[exprIdx];
  lgfx::LovyanGFX* target = gSpriteOk ? static_cast<lgfx::LovyanGFX*>(&gFrame)
                                      : static_cast<lgfx::LovyanGFX*>(&gTft);
  target->fillScreen(0x0000);

  // Outer sentient halo ring
  uint16_t ringCol = e.primary565;
  int rOuter = 116;
  target->drawCircle(120, 120, rOuter, ringCol);
  if (pulse > 0.05f) {
    target->drawCircle(120, 120, rOuter - 3, e.accent565);
    target->drawCircle(120, 120, rOuter - 5, e.accent565);
  }

  // Left & Right Eyes
  auto drawEye = [&](int cx, int cy, int openPct, int tiltSign) {
    int h = max(6, (44 * openPct) / 100);
    int w = 36;
    target->fillRoundRect(cx - w / 2, cy - h / 2, w, h, 10, e.primary565);
    if (h >= 16) {
      int pr = min(10, h / 3);
      target->fillCircle(cx, cy, pr, 0x0000);
      target->fillCircle(cx + 4, cy - 4, 3, 0xFFFF);
    }
    // Eyebrow
    if (e.browTilt != 0) {
      int dy = (e.browTilt * tiltSign) / 3;
      int by = cy - h / 2 - 8;
      target->drawLine(cx - 18, by - dy, cx + 18, by + dy, e.accent565);
      target->drawLine(cx - 18, by - dy + 1, cx + 18, by + dy + 1, e.accent565);
    }
  };
  drawEye(82, 106, e.eyeOpenL, 1);
  drawEye(158, 106, e.eyeOpenR, -1);

  // Mouth
  int my = 160;
  int mw = 38;
  int mh = max(3, static_cast<int>(e.mouthOpen + pulse * 14.0f));
  if (e.mouthOpen > 4 || pulse > 0.1f) {
    target->fillRoundRect(120 - mw / 2, my - mh / 2, mw, mh, 6, e.primary565);
  } else {
    int x0 = 120 - 18, x1 = 120, x2 = 120 + 18;
    int cy = my + e.mouthCurve / 3;
    target->drawLine(x0, my, x1, cy, e.primary565);
    target->drawLine(x1, cy, x2, my, e.primary565);
    target->drawLine(x0, my + 1, x1, cy + 1, e.primary565);
    target->drawLine(x1, cy + 1, x2, my + 1, e.primary565);
  }

  // Labels
  target->setTextDatum(MC_DATUM);
  target->setTextColor(e.accent565, 0x0000);
  target->drawString(e.name, 120, 42, 2);
  if (subtitle && subtitle[0] != '\0') {
    target->setTextColor(0xFFFF, 0x0000);
    target->drawString(subtitle, 120, 200, 2);
  }

  if (gSpriteOk) {
    gFrame.pushSprite(0, 0);
  }
}

// ============================================================================
// Speaker Playback Helpers (Safe 0.35f Cap + Stereo L=R)
// ============================================================================
static void playTone(uint16_t freqHz, uint16_t durMs) {
  if (!startSpkI2s()) return;
  uint32_t totalSamples = (kSampleRate * durMs) / 1000U;
  float phase = 0.0f;
  float inc = (freqHz > 0) ? (2.0f * 3.14159265f * freqHz) / static_cast<float>(kSampleRate) : 0.0f;

  uint32_t sent = 0;
  while (sent < totalSamples) {
    uint16_t n = min<uint32_t>(kChunkSamples, totalSamples - sent);
    for (uint16_t i = 0; i < n; ++i) {
      float env = 1.0f;
      uint32_t idx = sent + i;
      if (idx < 120) env = static_cast<float>(idx) / 120.0f;
      if (totalSamples - idx < 120) env = static_cast<float>(totalSamples - idx) / 120.0f;

      float s = (freqHz > 0) ? (sinf(phase) * 32767.0f * kSpkSafetyCap * env) : 0.0f;
      phase += inc;
      if (phase >= 6.2831853f) phase -= 6.2831853f;
      int16_t out16 = static_cast<int16_t>(s);
      gTxStereo[i * 2]     = out16;
      gTxStereo[i * 2 + 1] = out16;
    }
    size_t bw = 0;
    i2s_write(I2S_NUM_0, gTxStereo, n * 4, &bw, portMAX_DELAY);
    sent += n;
  }
}

static void playExpressionTune(size_t exprIdx) {
  const ExpressionDef& e = kExpressions[exprIdx];
  for (uint8_t i = 0; i < e.noteCount; ++i) {
    playTone(e.tune[i].freqHz, e.tune[i].durMs);
    playTone(0, 25);
  }
}

static void playRecordedEcho() {
  if (gRecCount == 0 || !startSpkI2s()) return;
  uint32_t pos = 0;
  uint32_t lastDrawMs = 0;
  while (pos < gRecCount) {
    uint16_t n = min<uint32_t>(kChunkSamples, gRecCount - pos);
    float sumSq = 0.0f;
    for (uint16_t i = 0; i < n; ++i) {
      float s = static_cast<float>(gRecBuf[pos + i]) * kSpkSafetyCap * kEchoPlaybackGain * 2.2f;
      if (s > 32767.0f * kSpkSafetyCap) s = 32767.0f * kSpkSafetyCap;
      if (s < -32768.0f * kSpkSafetyCap) s = -32768.0f * kSpkSafetyCap;
      int16_t out16 = static_cast<int16_t>(s);
      gTxStereo[i * 2]     = out16;
      gTxStereo[i * 2 + 1] = out16;
      float norm = fabsf(static_cast<float>(out16) / (32768.0f * kSpkSafetyCap));
      sumSq += norm * norm;
    }
    size_t bw = 0;
    i2s_write(I2S_NUM_0, gTxStereo, n * 4, &bw, portMAX_DELAY);
    pos += n;

    uint32_t now = millis();
    if (now - lastDrawMs >= 50) {
      lastDrawMs = now;
      float rms = sqrtf(sumSq / n);
      drawFace(11 /* TALKING */, "REPEATING YOU!", min(1.0f, rms * 2.2f));
    }
  }
  playTone(0, 80);
}

static void runAllExpressionsShowcase() {
  Serial.println(F("[SHOWCASE] Playing all 12 expressions with tunes..."));
  for (size_t i = 0; i < kExprCount; ++i) {
    Serial.printf("  -> %s\n", kExpressions[i].name);
    drawFace(i, "EXPRESSION TEST", 0.5f);
    playExpressionTune(i);
    delay(420);
  }
  Serial.println(F("[SHOWCASE] Complete! Back to listening."));
}

static void calibrateNoiseFloor() {
  if (!startMicI2s()) return;
  int16_t tmp[kChunkSamples];
  float sum = 0.0f;
  uint8_t count = 0;
  for (int i = 0; i < 15; ++i) {
    float rms = 0.0f;
    if (readMicChunk(tmp, rms)) {
      sum += rms;
      ++count;
    }
  }
  if (count > 0) {
    gNoiseFloor = max(0.008f, (sum / count));
  }
  Serial.printf("[MIC] Calibrated noise floor RMS = %.4f\n", gNoiseFloor);
}

// ============================================================================
// Setup & Main Loop
// ============================================================================
void setup() {
  Serial.begin(115200);
  delay(200);
  Serial.println(F("\n=== ARIA Echo + All Expressions Test Firmware ==="));
  Serial.println(F("Commands: 'expr' = play all expressions+tunes | 'cal' = recalibrate mic"));

  gTft.init();
  gTft.setRotation(0);
  gTft.setColorDepth(16);
  gTft.fillScreen(0x0000);

  gFrame.setColorDepth(16);
  gFrame.setPsram(false);
  gSpriteOk = (gFrame.createSprite(240, 240) != nullptr);
  Serial.printf("[TFT] GC9A01 init OK (full sprite=%d)\n", gSpriteOk ? 1 : 0);

  drawFace(0, "BOOTING...", 0.3f);
  playExpressionTune(0);
  calibrateNoiseFloor();
  drawFace(0, "SAY HI / HELLO", 0.0f);
}

void loop() {
  // Check Serial commands
  if (Serial.available() > 0) {
    String cmd = Serial.readStringUntil('\n');
    cmd.trim();
    if (cmd.equalsIgnoreCase("expr")) {
      runAllExpressionsShowcase();
      startMicI2s();
      drawFace(0, "SAY HI / HELLO", 0.0f);
      return;
    } else if (cmd.equalsIgnoreCase("cal")) {
      calibrateNoiseFloor();
    }
  }

  if (!startMicI2s()) {
    delay(100);
    return;
  }

  int16_t chunk[kChunkSamples];
  float rms = 0.0f;
  if (!readMicChunk(chunk, rms)) return;

  float triggerThresh = max(0.028f, gNoiseFloor * 2.6f);

  // Idle: adapt noise floor slowly
  if (rms < triggerThresh) {
    gNoiseFloor = gNoiseFloor * 0.98f + rms * 0.02f;
    static uint32_t lastIdleDraw = 0;
    if (millis() - lastIdleDraw > 250) {
      lastIdleDraw = millis();
      drawFace(0, "SAY HI / HELLO", 0.0f);
    }
    return;
  }

  // Speech detected! React immediately on TFT and record up to 2.5s
  Serial.printf("[MIC] Voice detected! RMS=%.4f (thresh=%.4f) Recording...\n", rms, triggerThresh);
  gRecCount = 0;
  memcpy(gRecBuf, chunk, kChunkSamples * sizeof(int16_t));
  gRecCount = kChunkSamples;

  uint32_t lastVoiceMs = millis();
  uint32_t lastDrawMs = 0;
  while (gRecCount + kChunkSamples <= kMaxRecSamples) {
    float r = 0.0f;
    if (readMicChunk(chunk, r)) {
      memcpy(gRecBuf + gRecCount, chunk, kChunkSamples * sizeof(int16_t));
      gRecCount += kChunkSamples;
      if (r >= triggerThresh * 0.75f) {
        lastVoiceMs = millis();
      }
      if (millis() - lastDrawMs >= 50) {
        lastDrawMs = millis();
        drawFace(2 /* EXCITED */, "HEARING YOU!", min(1.0f, r * 3.0f));
      }
      if (millis() - lastVoiceMs > 480 && gRecCount >= 16000 / 2) {
        break; // ~0.48s silence after speech
      }
    }
  }

  Serial.printf("[ECHO] Captured %lu samples (%.2fs). Repeating!\n",
                static_cast<unsigned long>(gRecCount),
                static_cast<float>(gRecCount) / kSampleRate);

  // React + Repeat what user said ("Hi" / "Hello")
  playTone(784, 70);
  playTone(1046, 90);
  playRecordedEcho();
  delay(250);

  // Next: Play all 12 expressions with each expression's tune!
  runAllExpressionsShowcase();

  // Re-arm microphone cleanly
  delay(200);
  startMicI2s();
  drawFace(0, "SAY HI / HELLO", 0.0f);
}
