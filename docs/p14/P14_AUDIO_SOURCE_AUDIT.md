# P14 Audio Source & Hardware Companion Audit (`P14_AUDIO_SOURCE_AUDIT.md`)

## 1. Speech Recognition (STT) Audit

- **Primary Engine**: `WhisperCppEngine.kt` (`libaria_whisper.so`, offline `whisper.cpp` v1.9.6 via JNI) orchestrated by `SttService` (`lib/core/voice/stt_service.dart`) and `WhisperCppSttProvider`, with Sherpa-ONNX fallback (`SherpaSttProvider`).
- **External PCM / WAV Support**: **Yes.** `WhisperCppEngine.transcribeFile(wavFilePath, ...)` decodes any standard 16 kHz mono 16-bit PCM RIFF WAV file (`readPcm16WavAsFloat`) and runs offline inference. Android `SpeechRecognizer` is **not** used.
- **Offline Operation**: **100% offline.** `translate = false` preserves original spoken languages.
- **Supported Languages**: Auto-detect (`auto`), English (`en`), Tamil (`ta`), Hindi (`hi`), and mixed-language speech (normalized by `SttTranscriptNormalizer`).
- **Integration Decision**: Keep `WhisperCppEngine` / `SttService` unchanged. Stream 16 kHz mono 16-bit PCM from the ESP32-C3 INMP441 mic into a standard 44-byte RIFF WAV file on Android and pass it directly to `SttService.transcribeAudioFile(...)`.

## 2. Text-to-Speech (TTS) Audit

- **Coordinator**: `TtsService` (`lib/core/voice/tts_service.dart`) routes across:
  1. `SherpaTtsProvider` (Piper VITS English) -> produces raw PCM chunks (`Uint8List` + `sampleRate`), streamed to `AudioPlaybackService`.
  2. `IndicTinyTtsProvider` (`IndicTinyTamilTtsEngine.kt` / `IndicTinyMultilingualTtsEngine.kt` for Tamil/Hindi) -> produces raw PCM chunks, streamed to `AudioPlaybackService`.
  3. `AndroidNativeTtsProvider` (`NativeAndroidTts.kt`) -> offline system TTS fallback. Supports `synthesizeToFile` so WAV/PCM output can also be extracted when routing to the robot speaker.
- **Text Preparation**: `TtsTextPreprocessor` + `spoken_text_preparer.dart` + `SpeechExpressionController` provide expression, speed, pitch, and pause metadata.
- **Playback Routing**: `AudioPlaybackService` -> `AudioPlatformChannel` (`com.aicompanion.app/audio_foundation`) -> `NativeAudioPlayer` (`AudioTrack`). By intercepting/routing `AudioPlaybackService` (and using `synthesizeToFile` when `AndroidNativeTts` is active), we preserve the exact ARIA voice without introducing a separate TTS engine.

## 3. Existing AI Conversation & Sync Bridge Audit

- `VoiceConversationController` (`lib/core/voice/voice_conversation_controller.dart`) manages single-flight turns: Mic -> `SttService` -> `BaseModeChatNotifier` (`AiChatController` / `CompanionChatController` + Gemma 4 E2B + SearchMob) -> `TtsService`.
- `companion_ai_sync_bridge.dart` already maps `VoiceState` and `ModeChatState` to BLE V3 activity commands (`idle`, `listening`, `thinking`, `searching`, `talking`).
- For P14, `talking` animation on the robot must be driven by **actual physical speaker playback** on the ESP32-C3 (`AudioManager` / `AudioTrack` / MAX98357A) rather than merely TTS text generation.

## 4. Existing Hardware Companion & Firmware Audit

- **MCU & Core**: ESP32-C3, `arduino-cli 1.5.0`, ESP32 Arduino Core `2.0.14`, `PartitionScheme=min_spiffs` (1,966,080 B max flash).
- **Baseline P13 Compilation**:
  - GC9A01 profile: `1,164,832` B Flash (59%), `56,068` B Static RAM (17%), `271,612` B free for local/heap.
  - Legacy SSD1306 profile: `1,071,672` B Flash (54%), `55,092` B Static RAM (16%), `272,588` B free.
- **BLE GATT Service**: `b3a10001-7c9b-4a28-9f6b-55e5f8020001`, Write `b3a10002`, Map `b3a10003`, Cap/Notify `b3a10004`.
- **I2S0 Pin Reservation (`BoardConfig.h` & `AudioCapability.h`)**:
  - Shared clocks: `SCK/BCLK = GPIO 0`, `WS/LRCLK = GPIO 1`.
  - INMP441 Mic `SD = GPIO 5` (`L/R = GND`).
  - MAX98357A Amp `DIN = GPIO 10` (0.5W 8-ohm speaker across `SPK+` / `SPK-`).
  - No conflict with GC9A01 SPI (`CS=3, RST=21, DC=7, MOSI=6, SCLK=4`) or USB CDC (`18, 19`).
  - Note: ESP32-C3 has **one** I2S peripheral (`I2S_NUM_0`); half-duplex RX/TX switching (or coordinated TX/RX teardown/init on shared BCLK/WS) is required.
- **Security Note**: Existing BLE V3 has no application-layer link encryption/pairing enforcement; Wi-Fi audio transport must use explicit device association + authenticated/encrypted local transport (HMAC-SHA256 challenge-response + ChaCha20/AES-CTR or TLS/PSK-derived session key).
- **Known Hardware Caveat**: Physical GC9A01 TFT display output was not visually verified on hardware in P13. All P14 audio drivers and Serial diagnostics must run independently of TFT operation.
