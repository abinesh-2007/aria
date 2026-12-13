/*
  ARIA MAX98357A Standalone Speaker Song Test (ESP32-C3)
  Plays a smooth, gentle melody with ADSR envelope on the 0.5W 8-ohm speaker.
  Pins:
    BCLK  = GPIO 0
    LRCLK = GPIO 1
    DIN   = GPIO 10
    SPK+ / SPK- -> 8-ohm 0.5W speaker (never tie either speaker pin to GND)

  Note: Uses stereo L=R I2S frames so MAX98357A plays cleanly regardless of
  whether SD pin selects Left, Right, or (L+R)/2.
*/

#include <Arduino.h>
#include <driver/i2s.h>
#include <math.h>

static constexpr int8_t PIN_I2S_BCLK = 0;
static constexpr int8_t PIN_I2S_WS   = 1;
static constexpr int8_t PIN_AMP_DIN  = 10;

static constexpr uint32_t SAMPLE_RATE = 16000;
static constexpr float SAFE_AMPLITUDE = 0.14f; // Conservative cap for 0.5W 8-ohm speaker

struct Note {
  uint16_t freqHz;
  uint16_t durationMs;
};

// Gentle, recognizable melody (Twinkle Twinkle + scale)
static constexpr Note kSong[] = {
  {523, 280}, {0, 40}, {523, 280}, {0, 40},
  {784, 280}, {0, 40}, {784, 280}, {0, 40},
  {880, 280}, {0, 40}, {880, 280}, {0, 40},
  {784, 520}, {0, 120},
  {698, 280}, {0, 40}, {698, 280}, {0, 40},
  {659, 280}, {0, 40}, {659, 280}, {0, 40},
  {587, 280}, {0, 40}, {587, 280}, {0, 40},
  {523, 580}, {0, 200},
};

bool initSpeakerI2s() {
  i2s_config_t cfg = {};
  cfg.mode = static_cast<i2s_mode_t>(I2S_MODE_MASTER | I2S_MODE_TX);
  cfg.sample_rate = SAMPLE_RATE;
  cfg.bits_per_sample = I2S_BITS_PER_SAMPLE_16BIT;
  cfg.channel_format = I2S_CHANNEL_FMT_RIGHT_LEFT; // Stereo L=R works for any MAX98357A SD config
  cfg.communication_format = I2S_COMM_FORMAT_STAND_I2S;
  cfg.intr_alloc_flags = ESP_INTR_FLAG_LEVEL1;
  cfg.dma_buf_count = 6;
  cfg.dma_buf_len = 256;
  cfg.tx_desc_auto_clear = true;

  i2s_pin_config_t pins = {};
  pins.bck_io_num = PIN_I2S_BCLK;
  pins.ws_io_num = PIN_I2S_WS;
  pins.data_out_num = PIN_AMP_DIN;
  pins.data_in_num = I2S_PIN_NO_CHANGE;

  if (i2s_driver_install(I2S_NUM_0, &cfg, 0, nullptr) != ESP_OK) return false;
  if (i2s_set_pin(I2S_NUM_0, &pins) != ESP_OK) {
    i2s_driver_uninstall(I2S_NUM_0);
    return false;
  }
  i2s_zero_dma_buffer(I2S_NUM_0);
  return true;
}

void playNote(uint16_t freqHz, uint16_t durationMs) {
  uint32_t totalSamples = (SAMPLE_RATE * durationMs) / 1000U;
  uint32_t attackSamples = min<uint32_t>(totalSamples / 5U, 320U);  // 20ms smooth attack
  uint32_t releaseSamples = min<uint32_t>(totalSamples / 4U, 640U); // 40ms smooth release

  int16_t stereoChunk[256 * 2];
  float phase = 0.0f;
  float phaseInc = (freqHz > 0) ? ((2.0f * 3.14159265f * freqHz) / SAMPLE_RATE) : 0.0f;

  uint32_t pos = 0;
  while (pos < totalSamples) {
    uint32_t n = min<uint32_t>(256U, totalSamples - pos);
    for (uint32_t i = 0; i < n; ++i) {
      uint32_t idx = pos + i;
      int16_t sample = 0;
      if (freqHz > 0) {
        float env = 1.0f;
        if (idx < attackSamples) {
          env = static_cast<float>(idx) / static_cast<float>(attackSamples);
        } else if (idx > totalSamples - releaseSamples) {
          env = static_cast<float>(totalSamples - idx) / static_cast<float>(releaseSamples);
        }
        // Soft fundamental + gentle 2nd harmonic for warm chime tone
        float wave = 0.85f * sinf(phase) + 0.15f * sinf(phase * 2.0f);
        sample = static_cast<int16_t>(wave * 32767.0f * SAFE_AMPLITUDE * env);
        phase += phaseInc;
        if (phase >= 6.2831853f) phase -= 6.2831853f;
      }
      stereoChunk[i * 2]     = sample; // Left
      stereoChunk[i * 2 + 1] = sample; // Right
    }
    size_t bw = 0;
    i2s_write(I2S_NUM_0, stereoChunk, n * 4, &bw, pdMS_TO_TICKS(100));
    pos += n;
  }
}

void playSong() {
  Serial.println(F("[SONG] Playing melody on MAX98357A..."));
  for (size_t i = 0; i < sizeof(kSong) / sizeof(kSong[0]); ++i) {
    playNote(kSong[i].freqHz, kSong[i].durationMs);
  }
  i2s_zero_dma_buffer(I2S_NUM_0);
  Serial.println(F("[SONG] Finished. Type 'play' in Serial Monitor to replay."));
}

void setup() {
  Serial.begin(115200);
  delay(1200);
  Serial.println(F("\nARIA MAX98357A Speaker Song Test Booting..."));
  if (!initSpeakerI2s()) {
    Serial.println(F("[SONG] ERROR: I2S TX init failed! Check GPIO 0, 1, 10."));
    return;
  }
  playSong();
}

void loop() {
  if (Serial.available() > 0) {
    String cmd = Serial.readStringUntil('\n');
    cmd.trim();
    if (cmd.equalsIgnoreCase("play")) {
      playSong();
    }
  }
  delay(20);
}
