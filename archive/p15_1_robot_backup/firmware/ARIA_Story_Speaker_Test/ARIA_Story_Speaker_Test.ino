/*
  ARIA Standalone Spoken Story Speaker Test
  - MCU: ESP32-C3
  - Display: 1.28" 240x240 GC9A01 Circular TFT (LovyanGFX)
    CS=3, RST=21, DC=7, MOSI=6, SCLK=4
  - Amp: MAX98357A I2S Amplifier + 8-ohm 0.5W Speaker
    BCLK=0, LRCLK=1, DIN=10 (Stereo L=R I2S frames, 0.35f safety cap)

  Plays a 17-second spoken short story through the physical speaker while
  animating ARIA's circular TFT face in sync with the speech amplitude.
  Type 'play' in Serial Monitor (115200 baud) to replay anytime.
*/

#include <Arduino.h>
#include <LovyanGFX.hpp>
#include <driver/i2s.h>
#include <math.h>
#include "story_pcm.h"

static constexpr int8_t PIN_TFT_CS   = 3;
static constexpr int8_t PIN_TFT_RST  = 21;
static constexpr int8_t PIN_TFT_DC   = 7;
static constexpr int8_t PIN_TFT_MOSI = 6;
static constexpr int8_t PIN_TFT_SCLK = 4;

static constexpr int8_t PIN_I2S_BCLK = 0;
static constexpr int8_t PIN_I2S_WS   = 1;
static constexpr int8_t PIN_AMP_DIN  = 10;

static constexpr uint32_t kI2sRate      = 16000;
static constexpr uint16_t kChunkSamples = 320;   // 160 input 8kHz samples -> 320 output 16kHz samples
static constexpr float    kSpkSafetyCap = 0.35f; // Conservative cap for 0.5W 8-ohm speaker

class AriaStoryTft : public lgfx::LGFX_Device {
  lgfx::Panel_GC9A01 _panel;
  lgfx::Bus_SPI      _bus;
public:
  AriaStoryTft() {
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

static AriaStoryTft gTft;
static LGFX_Sprite gFrame(&gTft);
static bool gSpriteOk = false;
static int16_t gTxStereo[kChunkSamples * 2];

static void initSpeakerI2s() {
  i2s_config_t cfg = {};
  cfg.mode                 = static_cast<i2s_mode_t>(I2S_MODE_MASTER | I2S_MODE_TX);
  cfg.sample_rate          = kI2sRate;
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

  i2s_driver_install(I2S_NUM_0, &cfg, 0, nullptr);
  i2s_set_pin(I2S_NUM_0, &pins);
  i2s_zero_dma_buffer(I2S_NUM_0);
}

static void drawStoryFace(const char* subtitle, float mouthAmp, uint16_t accentCol) {
  lgfx::LovyanGFX* target = gSpriteOk ? static_cast<lgfx::LovyanGFX*>(&gFrame)
                                      : static_cast<lgfx::LovyanGFX*>(&gTft);
  target->fillScreen(0x0000);
  target->drawCircle(120, 120, 116, 0x675E);
  if (mouthAmp > 0.08f) {
    target->drawCircle(120, 120, 113, accentCol);
  }

  // Expressive Orbit Eyes
  target->fillRoundRect(64, 84, 36, 38, 10, 0x675E);
  target->fillRoundRect(140, 84, 36, 38, 10, 0x675E);
  target->fillCircle(82, 103, 9, 0x0000);
  target->fillCircle(158, 103, 9, 0x0000);
  target->fillCircle(86, 98, 3, 0xFFFF);
  target->fillCircle(162, 98, 3, 0xFFFF);

  // Audio-reactive mouth
  int mh = max(4, static_cast<int>(4 + mouthAmp * 20.0f));
  target->fillRoundRect(100, 158 - mh / 2, 40, mh, 6, 0x675E);

  target->setTextDatum(MC_DATUM);
  target->setTextColor(accentCol, 0x0000);
  target->drawString("ARIA STORY", 120, 42, 2);
  target->setTextColor(0xFFFF, 0x0000);
  target->drawString(subtitle, 120, 200, 2);

  if (gSpriteOk) gFrame.pushSprite(0, 0);
}

static void playStory() {
  Serial.println(F("[STORY] Playing ARIA short story..."));
  uint32_t lastDrawMs = 0;
  for (uint32_t i = 0; i + 1 < kStorySampleCount; i += 160) {
    uint16_t inN = min<uint32_t>(160, kStorySampleCount - 1 - i);
    uint16_t outN = inN * 2;
    float sumSq = 0.0f;

    for (uint16_t k = 0; k < inN; ++k) {
      int16_t s0 = static_cast<int16_t>(kStoryPcm[i + k]) << 8;
      int16_t s1 = static_cast<int16_t>(kStoryPcm[i + k + 1]) << 8;
      int16_t sMid = static_cast<int16_t>((static_cast<int32_t>(s0) + s1) / 2);

      int16_t o0 = static_cast<int16_t>(s0 * kSpkSafetyCap);
      int16_t o1 = static_cast<int16_t>(sMid * kSpkSafetyCap);

      gTxStereo[k * 4 + 0] = o0;
      gTxStereo[k * 4 + 1] = o0;
      gTxStereo[k * 4 + 2] = o1;
      gTxStereo[k * 4 + 3] = o1;

      float n = fabsf(static_cast<float>(s0) / 32768.0f);
      sumSq += n * n;
    }

    size_t bw = 0;
    i2s_write(I2S_NUM_0, gTxStereo, outN * 4, &bw, portMAX_DELAY);

    uint32_t now = millis();
    if (now - lastDrawMs >= 50) {
      lastDrawMs = now;
      float rms = sqrtf(sumSq / inN);
      drawStoryFace("TELLING A STORY", min(1.0f, rms * 2.8f), 0x07EC);
    }
  }
  i2s_zero_dma_buffer(I2S_NUM_0);
  drawStoryFace("TYPE 'play' TO REPLAY", 0.0f, 0x041F);
  Serial.println(F("[STORY] Done! Type 'play' to hear it again."));
}

void setup() {
  Serial.begin(115200);
  delay(200);
  gTft.init();
  gTft.setRotation(0);
  gTft.setColorDepth(16);
  gTft.fillScreen(0x0000);
  gFrame.setColorDepth(16);
  gFrame.setPsram(false);
  gSpriteOk = (gFrame.createSprite(240, 240) != nullptr);

  initSpeakerI2s();
  drawStoryFace("STARTING STORY...", 0.2f, 0x675E);
  delay(300);
  playStory();
}

void loop() {
  if (Serial.available() > 0) {
    String cmd = Serial.readStringUntil('\n');
    cmd.trim();
    if (cmd.equalsIgnoreCase("play")) {
      playStory();
    }
  }
  delay(20);
}
