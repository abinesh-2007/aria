# ARIA Connect — Bot Delivery & Hardware Synchronization Architecture

## 1. Verified Hardware Reality (`ARIA_Orbit_Companion.ino`)

From the Phase C0 hardware audit of [`ARIA_Orbit_Companion.ino`](file:///a:/app/firmware/ARIA_Orbit_Companion/ARIA_Orbit_Companion.ino) (1,003 lines):
- **MCU & Display**: `ESP32C3 Dev Module` + `0.96" 128x64 I2C SSD1306 OLED` (`SDA=4`, `SCL=5`).
- **Audio Capability**: **NONE**. No I2S, PDM, PWM, internal DAC, speaker, or buzzer exists; ESP32-C3 has **no Bluetooth Classic (A2DP/HFP)** radio.
- **Implication**: All ARIA Connect TTS speech **must** play through Android `TtsService` -> `AudioTrack` / `TextToSpeech` (phone speaker or OS-paired Classic BT speaker/headset), while the ESP32-C3 receives **OLED expressions (`F|<expr>`) and mouth-sync amplitude (`A|<0..100>`)** over BLE GATT `b3a10002`.

---

## 2. Mobile-to-Robot Delivery Pipeline

```mermaid
sequenceDiagram
    participant Cloud as Supabase / FCM
    participant App as Recipient ARIA App
    participant Policy as BotPolicy & QuietHours
    participant TTS as TtsService (EN/TA/HI)
    participant BLE as CompanionBleManager
    participant ESP as ESP32-C3 OLED

    Cloud->>App: Encrypted message + deliver_to_bot=true
    App->>App: Decrypt via Double Ratchet
    App->>Policy: Check policy (friends_auto / ask) & allow_bot_speak
    alt Policy == friends_auto & BLE Connected
        Policy->>BLE: Send F|<emotion> (e.g. F|love) for 1.5s
        BLE->>ESP: b3a10002 -> F|love
        Policy->>TTS: SpokenTextPreparer -> TtsService.speak(text, lang)
        TTS->>BLE: Send F|talking + periodic A|<0..100> (every 80ms)
        BLE->>ESP: Mouth oval animates with speech amplitude
        TTS-->>Policy: Speech completed
        Policy->>BLE: Restore F|happy (2s) -> V|A
        Policy->>Cloud: Update receipt bot_played_at
    else Policy == friends_ask or BLE Disconnected
        App->>App: Show high-priority notification ("Play on ARIA")
    end
```

---

## 3. Emotion Signal & Expression Mapping (Resolving Firmware Gaps)

[`CompanionProtocol.kt`](file:///a:/app/android/app/src/main/kotlin/com/aicompanion/app/ai_companion/companion/CompanionProtocol.kt#L22-L39) and firmware `names[]` (`:119-129`) support exactly **16 expressions**:
`angry`, `confused`, `crying`, `excited`, `happy`, `listening`, `love`, `neutral`, `playful`, `sad`, `shy`, `sleeping`, `sleepy`, `surprised`, `talking`, `thinking`.

| ARIA Connect Signal | Target BLE Command | Fallback / Notes |
|---|---|---|
| `love` / `heart` | `F\|love` | Native firmware heart eyes (`heart()`) |
| `happy` / `joy` | `F\|happy` | Native `smile()` |
| `sad` | `F\|sad` | Native `sadBrows()` |
| `crying` | `F\|crying` | Native animated teardrops (`tear()`) |
| `shy` / `blush` | `F\|shy` | Native `blush()` |
| `playful` / `wink` | `F\|playful` | Native winking alternation (also fix `'WINK'`/`'CURIOUS'` mismatch in `bluetooth_companion_screen.dart:31-37` -> `'PLAYFUL'`/`'CONFUSED'`) |
| `excited` / `celebrate` | `F\|excited` | Native `excited` |
| `surprised` | `F\|surprised` | Native `surprised` |
| `hug` *(unsupported in fw)* | `F\|love` (or `F\|happy`) | **C1–C5**: Map in Android `ConnectEmotionMapper` without firmware change; **Optional Firmware V2.1**: add dedicated `hug` animation |
| `miss_you` *(unsupported in fw)* | `F\|sad` -> `F\|love` | **C1–C5**: Two-step sequence (`sad` 1.5s -> `love` 2.0s) |

---

## 4. Arbitration with Existing BLE Features (`B|`, `M|`, `P12.7 Navigation`)

Per `ARIA_Orbit_Companion.ino:495-525`, `renderFrame()` priority is:
1. **Navigation (`navActive && (MODE_AUTO || MODE_NAVIGATION)`)** — highest priority.
2. **Music (`MODE_MUSIC_DASHBOARD` or `MODE_AUTO && PLAYING/PAUSED`)**.
3. **Music Companion (`MODE_MUSIC_COMPANION`)**.
4. **Orbit Eyes (`MODE_FACE` or `MODE_AUTO` idle)**.

**Arbitration Rules for ARIA Connect**:
1. **Never interrupt active Navigation (`navActive`)** with `F|<expr>` visually—show Android notification + TTS if `allow_bot_speak`, or defer OLED reaction until navigation ends.
2. **During Music Playback**: Pause or duck `MediaSession`/music volume via Android `AudioManager.requestAudioFocus(AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK)` while `TtsService` speaks, then restore. If user wants the OLED face visible during an incoming Connect emotion in `V|A` mode, temporarily send `V|F` + `F|<expr>` for 4 seconds, then restore `V|A` (`CompanionPreferences.displayMode`).
3. **Lip-Sync Amplitude (`A|<0..100>`)**: Add `encodeAmplitude(int pct)` to `CompanionProtocol.kt` and drive it from `TtsService` / `AudioPlaybackService` RMS amplitude at ~12.5 Hz (80 ms, throttled and coalesced on `CompanionBleManager` queue so it never starves `B|` or `M|`).

---

## 5. Multilingual Local TTS Integration

- Incoming decrypted messages pass through existing [`SpokenTextPreparer`](file:///a:/app/lib/core/voice/spoken_text_preparer.dart#L83-L100) + [`TtsService`](file:///a:/app/lib/core/voice/tts_service.dart#L95) (`en`, `ta`, `hi`, Tanglish/Hinglish normalization, Indic Tiny Tamil / Sherpa-ONNX / Android Native fallback).
- Prepend optional sender prefix in recipient's `preferredLanguage`, e.g.:
  - English: `"Message from <Name>: <text>"`
  - Tamil: `"<Name> அனுப்பிய செய்தி: <text>"`
  - Hindi: `"<Name> का संदेश: <text>"`
- Enforce a **500-character spoken cap** on auto-bot playback (longer messages announce summary + full text on phone screen) and a **10-second per-sender cooldown** to prevent TTS flooding.
