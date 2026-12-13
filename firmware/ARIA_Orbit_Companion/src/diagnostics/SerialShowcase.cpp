#include "SerialShowcase.h"
#include "../expressions/ExpressionCatalog.h"
#include "../sequences/CinematicSequences.h"
#include "../themes/ColorPalette.h"
#include "../audio/AudioCapability.h"

namespace aria {

void SerialShowcase::recordFrameMetrics(uint32_t frameMs, uint32_t spiUs) {
  _lastMetricFrameMs = frameMs;
  _lastMetricSpiUs = spiUs;
}

void SerialShowcase::stepShowcase(CompanionRuntimeState& s, NavVectorFrame& nav, uint32_t nowMs) {
  if (!s.showcaseMode) return;
  uint32_t elapsed = (nowMs - s.showcaseStartMs) / 1000U;
  uint8_t stage = static_cast<uint8_t>((elapsed / 4U) % 8U);
  if (stage == 0) { s.displayMode = DisplayMode::FACE; s.expressionIdx = 0; }
  else if (stage == 1) { s.displayMode = DisplayMode::FACE; s.expressionIdx = static_cast<uint8_t>(findExpressionIndex("happy")); }
  else if (stage == 2) { s.displayMode = DisplayMode::FACE; s.expressionIdx = static_cast<uint8_t>(findExpressionIndex("love")); }
  else if (stage == 3) { s.displayMode = DisplayMode::FACE; s.expressionIdx = static_cast<uint8_t>(findExpressionIndex("curious")); }
  else if (stage == 4) { s.displayMode = DisplayMode::MUSIC_DASHBOARD; s.mediaStatus = MediaStatus::PLAYING; strcpy(s.mediaTitle, "ARIA Showcase"); strcpy(s.mediaArtist, "Orbit Studio"); s.mediaDurMs = 180000; s.mediaPosMs = (elapsed % 60) * 1000; }
  else if (stage == 5) { s.displayMode = DisplayMode::BATTERY; s.phoneBatteryPct = 82; s.phoneCharging = true; }
  else if (stage == 6) {
    s.displayMode = DisplayMode::NAVIGATION;
    nav.active = true; nav.isDemoFixture = true; nav.routeAvailable = true;
    nav.maneuverCode = 2; nav.distanceM = 120; nav.speedKmh = 36;
    strcpy(nav.maneuverLabel, "Turn right");
    nav.roadCount = 2;
    nav.roads[0].pointCount = 2; nav.roads[0].xs[0] = 0; nav.roads[0].ys[0] = 70; nav.roads[0].xs[1] = 0; nav.roads[0].ys[1] = -90;
    nav.roads[1].pointCount = 2; nav.roads[1].xs[0] = -80; nav.roads[1].ys[0] = -38; nav.roads[1].xs[1] = 80; nav.roads[1].ys[1] = -38;
    nav.routePointCount = 3; nav.routeXs[0] = 0; nav.routeYs[0] = 55; nav.routeXs[1] = 0; nav.routeYs[1] = -38; nav.routeXs[2] = 75; nav.routeYs[2] = -38;
  } else {
    s.displayMode = DisplayMode::CLOCK; nav.active = false; nav.isDemoFixture = false;
  }
}

void SerialShowcase::pollSerial(DisplayDriver& drv,
                                BleCompanionV3& ble,
                                CompanionRuntimeState& state,
                                NavVectorFrame& navVec,
                                uint32_t nowMs) {
  while (Serial.available() > 0) {
    char c = static_cast<char>(Serial.read());
    if (c == '\n' || c == '\r') {
      if (_len == 0) continue;
      _line[_len] = '\0';
      if (strcmp(_line, "help") == 0) {
        Serial.println(F("Commands: caps | perf | selftest | showcase | stop | list | F|<expr> | T|<theme> | C|<concept> | S|<seq> | V|<mode>"));
      } else if (strcmp(_line, "caps") == 0) {
        AudioCapabilityStatus aud = _audio ? _audio->status() : AudioCapabilityStatus{};
        Serial.printf("ARIA FW v3.1.0 | Display=%s (%ux%u) | Exprs=%u | Themes=%u | Seqs=%u | MicPin=%d SpkPin=%d MicInit=%d SpkInit=%d\n",
                      kBoard.isColor565 ? "GC9A01_RGB565" : "SSD1306_1BIT",
                      kBoard.width, kBoard.height, kExpressionCount, kThemeCount, kSequenceCount,
                      aud.micPinReserved, aud.spkPinReserved, aud.micInitialized, aud.spkInitialized);
      } else if (strcmp(_line, "audio_help") == 0) {
        Serial.println(F("Audio CLI: mic_test | mic_level | speaker_test | audio_status | audio_stop | audio_perf | audio_reset_key"));
      } else if (strcmp(_line, "audio_reset_key") == 0 && _voiceLink) {
        _voiceLink->clearLinkKey();
        Serial.println(F("VoiceLink pairing key cleared. Re-pair over BLE."));
      } else if (strcmp(_line, "mic_test") == 0 && _audio) {
        bool ok = _audio->startMicCapture();
        Serial.printf("mic_test start=%d (sampling 16kHz mono 32-bit->16-bit PCM; run 'mic_level' or 'audio_stop')\n", ok);
      } else if (strcmp(_line, "mic_level") == 0 && _audio) {
        const MicDiagnostics& m = _audio->micDiag();
        Serial.printf("Mic Samples=%lu Chunks=%lu RMS=%.4f Peak=%.4f Floor=%.4f Clip=%.2f%% Rate=%luHz Overruns=%lu\n",
                      static_cast<unsigned long>(m.totalSamples),
                      static_cast<unsigned long>(m.chunksCaptured),
                      m.lastRms, m.lastPeak, m.noiseFloorRms, m.clippingPct,
                      static_cast<unsigned long>(m.actualSampleRateHz),
                      static_cast<unsigned long>(m.overruns));
      } else if (strcmp(_line, "speaker_test") == 0 && _audio) {
        bool ok = _audio->startSafeTestTone(400, 440);
        Serial.printf("speaker_test 440Hz 400ms safeTone=%d vol=%u%% ceiling=%.2f\n",
                      ok, _audio->volumePct(), _audio->status().hardCeilingGain);
      } else if (strcmp(_line, "audio_status") == 0 && _audio) {
        const AudioCapabilityStatus& s = _audio->status();
        char ip[24] = "0.0.0.0";
        if (_voiceLink) _voiceLink->formatIpString(ip, sizeof(ip));
        Serial.printf("Audio Mode=%u MicInit=%d SpkInit=%d Vol=%u%% MicMute=%d SpkMute=%d NetState=%u IP=%s Auth=%d Key=%d\n",
                      static_cast<unsigned>(_audio->status().activeMode),
                      s.micInitialized, s.spkInitialized, s.volumePct,
                      s.micMuted, s.spkMuted,
                      _voiceLink ? static_cast<unsigned>(_voiceLink->netState()) : 0U,
                      ip,
                      _voiceLink ? _voiceLink->isClientAuthenticated() : 0,
                      _voiceLink ? _voiceLink->hasLinkKey() : 0);
      } else if (strcmp(_line, "audio_stop") == 0 && _audio) {
        if (_voiceLink) _voiceLink->cancelAll(*_audio, state);
        else { _audio->stopMicCapture(); _audio->stopSpeakerPlayback(true); }
        Serial.println(F("Audio stopped."));
      } else if (strcmp(_line, "audio_perf") == 0 && _audio) {
        const MicDiagnostics& mc = _audio->micDiag();
        const SpkDiagnostics& sp = _audio->spkDiag();
        Serial.printf("HeapFree=%lu MinFree=%lu LargestBlock=%lu FrameMs=%lu Ble=%d Net=%u MicOver=%lu SpkPlayed=%lu SpkUnder=%lu NetTx=%lu NetRx=%lu Drops=%lu AuthFail=%lu\n",
                      static_cast<unsigned long>(ESP.getFreeHeap()),
                      static_cast<unsigned long>(ESP.getMinFreeHeap()),
                      static_cast<unsigned long>(ESP.getMaxAllocHeap()),
                      static_cast<unsigned long>(_lastMetricFrameMs),
                      state.bleConnected ? 1 : 0,
                      _voiceLink ? static_cast<unsigned>(_voiceLink->netState()) : 0U,
                      static_cast<unsigned long>(mc.overruns),
                      static_cast<unsigned long>(sp.totalSamplesPlayed),
                      static_cast<unsigned long>(sp.underruns),
                      _voiceLink ? static_cast<unsigned long>(_voiceLink->bytesSent()) : 0UL,
                      _voiceLink ? static_cast<unsigned long>(_voiceLink->bytesReceived()) : 0UL,
                      _voiceLink ? static_cast<unsigned long>(_voiceLink->droppedPackets()) : 0UL,
                      _voiceLink ? static_cast<unsigned long>(_voiceLink->authFailures()) : 0UL);
      } else if (strcmp(_line, "perf") == 0) {
        Serial.printf("HeapFree=%lu MinFree=%lu LargestBlock=%lu FrameMs=%lu SpiUs=%lu\n",
                      static_cast<unsigned long>(ESP.getFreeHeap()),
                      static_cast<unsigned long>(ESP.getMinFreeHeap()),
                      static_cast<unsigned long>(ESP.getMaxAllocHeap()),
                      static_cast<unsigned long>(_lastMetricFrameMs),
                      static_cast<unsigned long>(_lastMetricSpiUs));
      } else if (strcmp(_line, "selftest") == 0) {
        drv.runHardwareSelfTest();
      } else if (strncmp(_line, "tft_test ", 9) == 0) {
        drv.runTftDiagnostic(_line + 9);
        Serial.printf("tft_test '%s' rendered.\n", _line + 9);
      } else if (strncmp(_line, "tft_spi ", 8) == 0) {
        uint32_t mhz = static_cast<uint32_t>(atoi(_line + 8));
        drv.setSpiWriteHz(mhz * 1000000UL);
        Serial.printf("TFT SPI write clock set to %lu MHz.\n", static_cast<unsigned long>(mhz));
      } else if (strcmp(_line, "showcase") == 0) {
        state.showcaseMode = true; state.showcaseStartMs = nowMs;
      } else if (strcmp(_line, "stop") == 0) {
        state.showcaseMode = false; navVec.active = false; navVec.isDemoFixture = false;
        state.displayMode = DisplayMode::AUTO;
      } else if (strcmp(_line, "list") == 0) {
        for (uint8_t i = 0; i < kExpressionCount; ++i) {
          Serial.print(kExpressions[i].id); Serial.print(i + 1 < kExpressionCount ? ", " : "\n");
        }
      } else {
        ble.applyTextCommand(_line, state, navVec, nowMs);
      }
      _len = 0;
    } else if (_len + 1 < sizeof(_line)) {
      _line[_len++] = c;
    }
  }
}

} // namespace aria
