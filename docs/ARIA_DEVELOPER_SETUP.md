# ARIA — LIVING INTELLIGENCE: Developer Setup & Architecture Guide

This document explains how to build, run, test, and extend **ARIA** (`A:\app`) — an offline-first, multilingual Flutter + Android Kotlin AI companion powered by on-device **LiteRT-LM (Gemma 4 E2B)**, offline **Whisper.cpp STT**, offline **Sherpa-ONNX / Indic Tiny / Android Native TTS**, **SearchMob** grounded web search, **BLE ESP32-C3 ARIA-Orbit** hardware sync, and the signature interactive 3D **ARIA Core**.

> For visual tokens, WCAG AA contrast contracts, ARIA Core state mappings, typography, icon rules, and responsive breakpoints, see the authoritative 7-section Figma MCP Design System Rules specification: **[`docs/ARIA_DESIGN_SYSTEM_RULES.md`](ARIA_DESIGN_SYSTEM_RULES.md)**.

---

## 1. Prerequisites

- **Flutter SDK**: 3.x with Dart `^3.10.8` (includes `impellerc` for AOT GLSL fragment shader compilation)
- **Android SDK**: API 34+ (Android 14/15), `adb` in `%LOCALAPPDATA%\Android\Sdk\platform-tools\adb.exe`
- **Java / Gradle**: JDK 17+ for Android builds
- **Target Device / Emulator**: `arm64-v8a` or `x86_64` Android device with >= 4 GB RAM and >= 3 GB free storage for Gemma 4 E2B

---

## 2. Project Structure Overview

```text
A:\app\
├── pubspec.yaml                  # Dependencies + `flutter: shaders: - shaders/aria_core.frag`
├── shaders/
│   └── aria_core.frag            # GLSL 460 3D raymarched sculptural ARIA Core fragment shader
├── docs/
│   ├── ARIA_DESIGN_SYSTEM_RULES.md # Authoritative 7-section Figma MCP Design System Rules
│   └── ARIA_DEVELOPER_SETUP.md   # This build, shader, theming & platform-channel guide
├── lib/
│   ├── main.dart                 # App entry point, GlobalErrorHandler, ProviderScope
│   ├── app/
│   │   ├── app.dart              # AICompanionApp: 4-theme MaterialApp.router + lifecycle observer
│   │   ├── router.dart           # GoRouter graph + StatefulShellRoute + /appearance-studio
│   │   └── theme/                # ThemeModeNotifier, AriaThemePresetNotifier, AppTheme shims
│   ├── core/
│   │   ├── aria_core/            # Signature 3D ARIA Core engine (Prototype A GLSL + Prototype B Mesh)
│   │   ├── ai/                   # ModeChatState, prompts, conversation repository, emotion/language
│   │   ├── constants/            # AppConstants (brand + canonical route paths)
│   │   ├── memory/               # On-device MemoryManager, extractor, privacy filter, repository
│   │   ├── multimodal/           # Image, PDF/TXT/MD document, and video keyframe processors
│   │   ├── search/               # P9 SearchMob / grounded search routing, evidence builder, guard
│   │   ├── services/             # GemmaEngine (LiteRT-LM platform channel) & background downloads
│   │   ├── theme/                # Living Intelligence 4-theme Design System (design_system.dart)
│   │   └── voice/                # Whisper.cpp STT, Sherpa/Indic/Android TTS, voice packs, permissions
│   ├── features/
│   │   ├── ai_chat/              # Focused AI Assistant chat screen & controller
│   │   ├── ai_models/            # Model Manager screen, controller, storage & download state
│   │   ├── companion/            # Warm emotional Companion screen & controller
│   │   ├── help/                 # Built-in Setup & Troubleshooting Guide (/help, EN + தமிழ்)
│   │   ├── memory/               # Local Memory Manager screen
│   │   ├── navigation/           # MainShell (adaptive NavigationBar <600dp / NavigationRail >=600dp)
│   │   ├── onboarding/           # Living SplashScreen + 7-step Setup Wizard (/onboarding, /setup)
│   │   ├── robot/                # Bluetooth Companion (ARIA-Orbit BLE + notification listener)
│   │   ├── settings/             # Settings, Appearance Studio (/appearance-studio), Profile, Persona
│   │   └── voice/                # Voice Studio screen
│   └── shared/
│       ├── models/               # Shared domain models (ChatMessage, UserProfile)
│       ├── providers/            # Shared Riverpod providers
│       └── widgets/              # Reusable UI kit (shared_widgets.dart barrel)
└── android/app/src/main/         # Kotlin platform channels, BLE GATT, downloads, audio, manifest
```

---

## 3. Signature 3D ARIA Core & GLSL Shader (`shaders/aria_core.frag` + `lib/core/aria_core/`)

ARIA's centerpiece visual is the interactive 3D **ARIA Core** (`AriaCore` and `LiveAriaCore` exported from `package:ai_companion/core/aria_core/aria_core.dart`), powered by two complementary rendering engines:

- **GLSL Fragment Shader (`shaders/aria_core.frag`)**:
  - Registered in `pubspec.yaml` under `flutter: shaders: - shaders/aria_core.frag` and compiled AOT by Flutter's `impellerc`.
  - Loaded lazily via `ui.FragmentProgram.fromAsset('shaders/aria_core.frag')` with 31 packed float uniforms driving a raymarched SDF liquid-metal sphere, internal refracted gyroid light filaments, Fresnel iridescence, 3-point specular lighting, and theme-aware light/dark aura.
  - Paired in `AriaCoreShaderPrototype` with a depth-sorted `CustomPainter` rendering gyroscopic orbital rings, source-discovery radar scan arcs, and real token-arrival photon pulse bursts.
- **Pure-Canvas 3D Geodesic Mesh Fallback (`AriaCoreMeshPrototype`)**:
  - Zero-shader 3D-projected subdivided icosphere (Level 2: 162 vertices / 320 faces; Level 1: 42 vertices / 80 faces) with depth-sorted facets and specular shading.
  - Acts as the zero-flash automatic fallback while the shader loads, on unsupported GPUs, in headless tests, and in `reduced` / `staticFallback` modes.

### ARIA Core Quality Modes (`AriaCoreQuality` + `ariaCoreQualityProvider`)

Persisted locally to `/data/user/0/com.aicompanion.app.ai_companion/files/settings/aria_core_quality.json` (skipped under `FLUTTER_TEST` and non-Android):

| Quality Tier | Engine | Shader Steps / Frame Pacing | Behavior |
|---|---|---|---|
| `AriaCoreQuality.high` | Prototype A (GLSL) | 34 steps, 60 FPS | Full volumetric raymarched depth and specular refraction |
| `AriaCoreQuality.balanced` *(Default)* | Prototype A (GLSL) | 18 steps, 60 FPS | Smooth everyday mobile balance of craft and thermals |
| `AriaCoreQuality.reduced` | Prototype B (Canvas Mesh) | L1 mesh, ~30 FPS (`33ms`) | Zero fragment-shader GPU load for lower battery/thermal impact |
| `AriaCoreQuality.staticFallback` | Prototype B (Single Paint) | 0 ticks | Crisp non-animated 3D sculptural emblem; automatically engaged when OS Reduced Motion (`MediaQuery.disableAnimationsOf`) is active |

> **Honest Telemetry Contract**: `LiveAriaCore` binds strictly to real providers (`ariaCoreLiveStateProvider` / `ariaCoreLiveStateForModeProvider`). Microphone amplitude only animates during real audio capture, token pulses only fire on real streamed LiteRT-LM tokens, and TTS playback renders an honest smooth vocal cadence without fabricating audio RMS waveforms.

---

## 4. Living Intelligence 4-Theme System & Appearance Studio

ARIA ships with **4 WCAG AA verified themes** (`AriaThemePreset` in `lib/core/theme/aria_theme_preset.dart`), exposed through `lib/core/theme/design_system.dart` (`AriaTheme`, `AriaColors`, `AriaThemeTokens`, `AriaTactileScale`, `AriaFocusGlow`) and managed via `ariaThemePresetProvider`, `ariaDarkThemePresetProvider`, and `themeModeProvider` in `lib/app/theme/theme_provider.dart`:

| Theme Preset | Enum Value | Polarity | Signature Palette |
|---|---|---|---|
| **Solar Forge** *(Default)* | `AriaThemePreset.solarForge` | Dark | Obsidian (`#0B0E13`), Molten Orange (`#FF7145`), Electric Lime (`#C9F66C`) |
| **Abyss Bloom** | `AriaThemePreset.abyssBloom` | Dark | Deep Ocean (`#061C1D`), Bioluminescent Mint (`#55E9C7`), Warm Champagne (`#FFB979`) |
| **Porcelain Voltage** | `AriaThemePreset.porcelainVoltage` | Light | Editorial Warm Porcelain (`#F3F0E8`), Electric Cobalt (`#2F55E7`), Coral (`#FC765D`) |
| **Velvet Plasma** | `AriaThemePreset.velvetPlasma` | Dark | Midnight Velvet (`#16101E`), Rose Plasma (`#F6A2DB`), Ice Mint (`#92F2E1`) |

- **Appearance Studio (`/appearance-studio`)**: Root-pushed `AppearanceStudioScreen` lets users live-preview all 4 themes, switch `ThemeMode` (`Dark` / `Light` / `System`), test all 4 `AriaCoreQuality` tiers, and inspect the interactive 3D `AriaCore` in real time.
- **Persistence**: Theme preset selection is persisted to `theme_preset.json` (preserving `lastDarkPreset` so `ThemeMode.system` seamlessly pairs `Porcelain Voltage` in daytime light mode with the user's chosen dark preset at night).
- **Design System Rules**: Refer to [`docs/ARIA_DESIGN_SYSTEM_RULES.md`](ARIA_DESIGN_SYSTEM_RULES.md) before adding new widgets, tokens, or screens.

---

## 5. Navigation & Adaptive Shell (`lib/app/router.dart` + `main_shell.dart`)

ARIA uses `GoRouter` with a `StatefulShellRoute.indexedStack` inside `MainShell` so switching tabs preserves scroll position and never resets active LiteRT-LM sessions:

- **Adaptive Chrome (`MainShell`)**:
  - `width < 600dp` (Compact phone): Polished M3 `NavigationBar` with smooth animated selection feedback and hairline `AriaThemeTokens.subtleBorder`.
  - `600dp <= width < 840dp` (Medium tablet / landscape): Adaptive `NavigationRail` (`extended: false`) alongside the preserved `IndexedStack`.
  - `width >= 840dp` (Expanded tablet): Extended `NavigationRail` (`extended: true`) with ARIA header.
  - **Live Badges**: Voice tab reflects live activity across **both** `companionVoiceProvider` and `aiChatVoiceProvider`; Memory tab shows pending suggestion count; Settings tab indicates active model downloads or load errors.

| Tab / Route | Path | Screen | Notes |
|---|---|---|---|
| Splash | `/splash` | `SplashScreen` | Living `AriaCore` launch check; auto-skips wizard for returning users |
| Setup Wizard | `/onboarding`, `/setup` | `OnboardingScreen` | 7-step living onboarding with real hardware/model/voice checks (`/setup` is re-runnable) |
| Tab 0 | `/companion` | `CompanionScreen` | Default landing tab with hero & compact `LiveAriaCore` |
| Tab 1 | `/chat` | `AIChatScreen` | Technical/multimodal assistant & SearchMob citations |
| Tab 2 | `/voice` | `VoiceStudioScreen` | Immersive voice-first studio |
| Tab 3 | `/memory` | `MemoryManagerScreen` | Local memory approval & history |
| Tab 4 | `/settings` | `SettingsScreen` | Sub-routes: `profile`, `companion`, `bluetooth-companion` |
| Appearance Studio | `/appearance-studio` | `AppearanceStudioScreen` | 4-theme live switcher & ARIA Core quality studio |
| Model Manager | `/models` | `ModelManagerScreen` | Accessed via `Settings → AI Models` (pushed via `context.push('/models')`) |
| Built-in Help | `/help` | `SetupHelpScreen` | Bilingual (English + தமிழ்) offline guide & troubleshooting |

---

## 6. Android Platform Channels (`android/app/src/main/`)

`MainActivity.kt` registers 8 platform channels:
1. `com.aicompanion.app/ai_engine` & `ai_stream` — LiteRT-LM inference, model validation, resource profile, streaming tokens
2. `ModelDownloadPlatformChannel` — Resumable foreground `dataSync` service for ~2.4 GB model downloads
3. `AudioPlatformChannel` — `RECORD_AUDIO` permission, native `AudioRecord`, playback, Whisper.cpp STT, Indic Tiny & Android TTS
4. `DocumentPlatformChannel` — SAF picker for PDF/TXT/MD
5. `VideoPlatformChannel` — Video picker & keyframe extraction
6. `SystemPlatformChannel` — Storage stats & system intents
7. `EmbeddedSearchBridge` — On-device SearchMob / web search bridge
8. `CompanionPlatformChannel` — BLE ESP32-C3 ARIA-Orbit sync + `NotificationListenerService`

### Placing a Model File Manually on Emulator / Device

```powershell
# Push an existing LiteRT-LM model to the device without re-downloading
adb push gemma-4-E2B-it.litertlm /sdcard/Download/gemma-4-E2B-it.litertlm
```

Then open **Settings → AI Models → Advanced → Import Model** (or copy into app private storage `/data/user/0/com.aicompanion.app.ai_companion/files/models/`).

### Android 13+ Sideloaded Notification Access

For debug/sideloaded APKs on Android 13+, Android restricts `NotificationListenerService` by default:
1. Open **Android Settings → Apps → ARIA**
2. Tap **⋮ (top-right) → Allow restricted settings**
3. Return to **Notification Access** and enable **ARIA**

---

## 7. Local Persistence & Testing Safety

Settings persisted as local JSON under `/data/user/0/com.aicompanion.app.ai_companion/files/settings/` (including `theme_mode.json`, `theme_preset.json`, `aria_core_quality.json`, `onboarding_state.json`, `user_profile.json`, and `voice_settings_*.json`) automatically **skip disk I/O when `FLUTTER_TEST` is set or on non-Android platforms** so unit and widget tests remain deterministic and fast.

---

## 8. Common Commands

```powershell
# Static analysis
dart analyze lib/ test/

# Run ARIA Core benchmark, Living Intelligence UI & widget regression tests
flutter test test/aria_core_benchmark_test.dart test/aria_p10_redesign_ui_test.dart test/widget_test.dart --no-pub

# Run full Flutter test suite
flutter test test/ --no-pub -j 2

# Build debug APK
flutter build apk --debug

# Install & launch on connected Android device / emulator
flutter run
```
