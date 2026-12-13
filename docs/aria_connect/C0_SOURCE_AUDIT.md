# ARIA Connect — Phase C0 Source Audit

**Scope**: Read-only audit of `a:\app` prior to ARIA Connect implementation.  
**Verification Date**: 2026-12-07  
**Baseline Tooling**:
- `Flutter 3.38.9` (`stable`), `Dart 3.10.8`, `DevTools 2.51.1`
- `Node v24.15.0`, `firebase-tools 15.15.0`
- `flutter analyze --no-pub lib test`: **0 issues** (`ran in 14.0s`)
- `flutter test --no-pub test/companion_ble_test.dart test/navigation_map_test.dart test/navigation_golden_test.dart test/aria_p10_redesign_ui_test.dart test/widget_test.dart`: **39/39 passed**
- Android Gradle JVM tests (`.\gradlew.bat :app:testDebugUnitTest`): **not executed** in this shell (`JAVA_HOME` / `java` unset in environment PATH).

---

## 1. Entry Points, Navigation Shell & State Management

| Area | Verified Implementation | Exact Location |
|---|---|---|
| App Entry | `main()` calls `WidgetsFlutterBinding.ensureInitialized()`, `GlobalErrorHandler.initialize()`, `ProviderScope(child: AICompanionApp())` | [`lib/main.dart`](file:///a:/app/lib/main.dart#L7-L21) |
| Root App & Lifecycle | `AICompanionApp` (`ConsumerStatefulWidget` + `WidgetsBindingObserver`); eagerly initializes `modelManagerProvider` & `navigationControllerProvider`; reloads on `resumed`; listens to `pendingSharedDestination` | [`lib/app/app.dart`](file:///a:/app/lib/app/app.dart#L14-L92) |
| Routing | `GoRouter appRouter` (`initialLocation: /splash`); root routes `/splash`, `/onboarding`, `/setup`, `/help`, `/models`, `/appearance-studio`, `/navigation`; `StatefulShellRoute.indexedStack` with 5 branches (`/companion`, `/chat`, `/voice`, `/memory`, `/settings` + children `profile`, `companion`, `bluetooth-companion`); secondary routes `/`, `/tools`, `/contacts` | [`lib/app/router.dart`](file:///a:/app/lib/app/router.dart#L25-L243) |
| Navigation Shell | `MainShell` uses `AriaLayout.sizeClassOf(context)`: `<600dp` Material 3 `NavigationBar` (5 tabs), `>=600dp` `NavigationRail` (extended at `>=840dp`) | [`lib/features/navigation/presentation/main_shell.dart`](file:///a:/app/lib/features/navigation/presentation/main_shell.dart#L20-L450) |
| Route Constants | 19 route constants; `routeRobot = '/robot'` is declared but unmapped in `router.dart` | [`lib/core/constants/app_constants.dart`](file:///a:/app/lib/core/constants/app_constants.dart#L11-L30) |
| State Management | `flutter_riverpod: ^3.3.2` exclusively (`Provider`, `Provider.family`, `NotifierProvider`); no `riverpod_annotation` codegen, no `StateProvider`, no `StateNotifierProvider` | [`pubspec.yaml`](file:///a:/app/pubspec.yaml#L37) |

---

## 2. User Identity, Onboarding, Contacts & Settings

1. **No Authentication / Account Layer**:
   - `pubspec.yaml` (`:30-47`) contains **zero** auth, secure-storage, SQLite, Supabase, or Firebase packages (`path_provider: ^2.1.6`, `http: ^1.6.0` only).
   - Identity is a single local `UserProfile` (`id`, `displayName`, `email?`, `bio?`, `companionNickname?`, `companionPersonality`, `companionAvatar`, `preferredLanguage`) in [`lib/shared/models/user_profile.dart`](file:///a:/app/lib/shared/models/user_profile.dart#L2-L82).
   - Missing `id` defaults to hardcoded `'usr_1'` in 5 locations: [`user_profile.dart`](file:///a:/app/lib/shared/models/user_profile.dart#L61-L63), [`profile_screen.dart`](file:///a:/app/lib/features/settings/presentation/screens/profile_screen.dart#L81), [`companion_customization_screen.dart`](file:///a:/app/lib/features/settings/presentation/screens/companion_customization_screen.dart#L140), [`settings_screen.dart`](file:///a:/app/lib/features/settings/presentation/screens/settings_screen.dart#L120), [`setup_wizard_steps.dart`](file:///a:/app/lib/features/onboarding/presentation/widgets/setup_wizard_steps.dart#L359).
   - `currentUserProvider` initializes as `null` and hydrates asynchronously via `_loadPersistedProfile()` ([`shared_providers.dart`](file:///a:/app/lib/shared/providers/shared_providers.dart#L9-L82)).

2. **Onboarding**:
   - 7-step wizard (`kOnboardingTotalSteps = 7`) in [`onboarding_controller.dart`](file:///a:/app/lib/features/onboarding/presentation/controllers/onboarding_controller.dart#L9) and [`setup_wizard_steps.dart`](file:///a:/app/lib/features/onboarding/presentation/widgets/setup_wizard_steps.dart#L29-L1582): Welcome (offline privacy promise), Language (`en`, `ta`, `hi`, `auto`) + Personality, Device Readiness, AI Model, Voice, Optional Features (BLE + NotificationListener), Ready.

3. **Contacts (Mock Scaffolding & Orphaned Route)**:
   - `ContactsNotifier` ([`contacts_controller.dart`](file:///a:/app/lib/features/contacts/presentation/controllers/contacts_controller.dart#L70-L171)) holds 4 hardcoded mock `ContactItem`s (`c1`–`c4`) and 1 hardcoded `pendingRequests` string in RAM only (no `toJson`/`fromJson`, no disk persistence, IDs via `DateTime.now().millisecondsSinceEpoch`).
   - `ContactsScreen` ([`contacts_screen.dart`](file:///a:/app/lib/features/contacts/presentation/screens/contacts_screen.dart#L13-L383)) shows a `'Local Directory Preview'` banner (`:180-182`).
   - `routeContacts = '/contacts'` ([`router.dart`](file:///a:/app/lib/app/router.dart#L235-L241)) has **no inbound navigation link** from any production screen.

---

## 3. Persistence & Storage Audit

- **Hardcoded Android JSON Files** (`/data/user/0/com.aicompanion.app.ai_companion/files/...` via `dart:io` without `path_provider`):
  - `settings/user_profile.json` ([`shared_providers.dart`](file:///a:/app/lib/shared/providers/shared_providers.dart#L33-L81))
  - `settings/theme_mode.json`, `settings/theme_preset.json` ([`theme_provider.dart`](file:///a:/app/lib/app/theme/theme_provider.dart#L69-L262))
  - `settings/aria_core_quality.json` ([`aria_core_state.dart`](file:///a:/app/lib/core/aria_core/aria_core_state.dart#L558-L603))
  - `settings/onboarding_state.json` ([`onboarding_controller.dart`](file:///a:/app/lib/features/onboarding/presentation/controllers/onboarding_controller.dart#L108-L177))
  - `settings/voice_settings_<modeKey>.json` ([`voice_settings_repository.dart`](file:///a:/app/lib/core/voice/voice_settings_repository.dart#L26-L96))
  - `conversations/companion_conversations.json` & `ai_chat_conversations.json` ([`conversation_repository.dart`](file:///a:/app/lib/core/ai/conversation_repository.dart#L17-L123)) — full-blob rewrite on 120 ms coalesced timer, no atomic temp-file rename, no encryption, no pagination.
  - `memory/memory_store.json` ([`memory_repository.dart`](file:///a:/app/lib/core/memory/memory_repository.dart#L29-L152))
  - `settings/search_settings.json`, `settings/model_settings.json`, `navigation/provider_settings.json`, `navigation/active_route_cache.json`.
- **Note**: `GemmaEngine.getModelDirectory()` non-Android fallback uses `/data/user/0/com.aicompanion.app/files/models` ([`gemma_engine.dart`](file:///a:/app/lib/core/services/gemma_engine.dart#L44)), missing `.ai_companion`.
- **Native Android `SharedPreferences`**:
  - `aria_companion_prefs` ([`CompanionPreferences.kt`](file:///a:/app/android/app/src/main/kotlin/com/aicompanion/app/ai_companion/companion/CompanionPreferences.kt#L14-L33))
  - `model_download_state_prefs` ([`DownloadStateStore.kt`](file:///a:/app/android/app/src/main/kotlin/com/aicompanion/app/ai_companion/download/DownloadStateStore.kt#L13-L29))

---

## 4. Hardware, ESP32-C3 Firmware & BLE Companion Audit

- **Firmware**: [`ARIA_Orbit_Companion.ino`](file:///a:/app/firmware/ARIA_Orbit_Companion/ARIA_Orbit_Companion.ino) (1,003 lines) for `ESP32C3 Dev Module` + `0.96" 128x64 I2C SSD1306 OLED` (`SDA=4`, `SCL=5`, `0x3C`/`0x3D`, 400 kHz).
- **Audio Hardware Verdict**: **NONE (OLED-only)**. ESP32-C3 silicon has no Bluetooth Classic (BR/EDR A2DP/HFP) and no internal DAC; firmware has zero I2S/PDM/PWM/DAC/speaker code. All ARIA TTS plays through Android `AudioTrack` / `TextToSpeech` (phone speaker or OS-paired Classic BT speaker/headset).
- **GATT Service & Characteristics** ([`ARIA_Orbit_Companion.ino`](file:///a:/app/firmware/ARIA_Orbit_Companion/ARIA_Orbit_Companion.ino#L50-L54), [`CompanionProtocol.kt`](file:///a:/app/android/app/src/main/kotlin/com/aicompanion/app/ai_companion/companion/CompanionProtocol.kt#L10-L16)):
  - Name: `"ARIA-Orbit"`, Service: `b3a10001-7c9b-4a28-9f6b-55e5f8020001`
  - Text Control (`WRITE | WRITE_NR`): `b3a10002-...` (`B|<pct>|<0|1>`, `M|<P|A|S>|<pos>|<dur>|<title>|<artist>`, `V|<A|F|M|C|N>`, `F|<expr>`, `A|<0..100>`)
  - Binary MiniMap v2 (`WRITE | WRITE_NR`): `b3a10003-...` (`0x01` start, `0x02` chunk, `0x03` commit+CRC32, `0x04` stop, `0x05` cap req)
  - Cap & ACK Notify (`READ | NOTIFY`): `b3a10004-...` (`0x81` cap, `0x82` ACK)
  - Requested MTU: `185` (`maxChunkSize = min(mtu - 3, 180).coerceAtLeast(20)`).
- **16 Supported Expressions**: `angry`, `confused`, `crying`, `excited`, `happy`, `listening`, `love`, `neutral`, `playful`, `sad`, `shy`, `sleeping`, `sleepy`, `surprised`, `talking`, `thinking`.
- **Verified App/Firmware Mismatches**:
  1. [`bluetooth_companion_screen.dart`](file:///a:/app/lib/features/robot/presentation/screens/bluetooth_companion_screen.dart#L31-L37) includes `'CURIOUS'` and `'WINK'`, which return `null` in [`CompanionProtocol.kt`](file:///a:/app/android/app/src/main/kotlin/com/aicompanion/app/ai_companion/companion/CompanionProtocol.kt#L90-L94).
  2. `A|<0..100>` speech amplitude exists in firmware (`:420-430, 635-643`) but has no encoder or TTS hook in Android.
  3. `hug` and `miss_you` do **not** exist in firmware (`love`, `happy`, `sad`, `crying`, `shy` do).
- **OLED Priority** (`renderFrame`, `:495-525`): Navigation (`navActive` + `V|A`/`V|N`, 12s stale timeout) > Music (`V|M` or `V|A` + `PLAYING`/`PAUSED`, 15s stale timeout) > Music Companion (`V|C`) > Orbit Eyes (`V|F` or `V|A` idle). `F|<expr>` does not override active Navigation or Music in `V|A` mode.

---

## 5. Android Manifest, Build, AI/TTS & Play Protect Audit

- **Gradle & Manifest** ([`build.gradle.kts`](file:///a:/app/android/app/build.gradle.kts#L10-L136), [`AndroidManifest.xml`](file:///a:/app/android/app/src/main/AndroidManifest.xml#L1-L122)):
  - `applicationId = "com.aicompanion.app.ai_companion"`, `minSdk = 26`, `compileSdk/targetSdk = flutter.targetSdkVersion`.
  - Release build currently uses `signingConfig = signingConfigs.getByName("debug")` (`build.gradle.kts:59`) — **must be replaced** with a production upload keystore before commercial release.
  - Native AI: LiteRT-LM `0.19.0` (Gemma 4 E2B, 4096 context tokens, `AdaptiveModelLifecycleManager` unloads on memory pressure), ONNX Runtime `1.20.0`, Sherpa-ONNX `^2.0.1`, Whisper.cpp.
  - Multilingual TTS: `TtsService` (`en`, `ta`, `hi`, mixed via `SpokenTextPreparer`, `TamilNumberNormalizer`, `HindiNumberNormalizer`, `IndicTinyTtsProvider`, `SherpaTtsProvider`, `AndroidNativeTtsProvider`).
  - **Foreground Services**: `ModelDownloadService` (`dataSync`), `CompanionSyncService` (`connectedDevice`), `NavigationLocationService` (`location`).
  - **Play Protect Sensitive Declaration**: `CompanionNotificationListener` (`BIND_NOTIFICATION_LISTENER_SERVICE`) scoped strictly to `com.google.android.apps.maps` + `MediaSessionManager` ([`CompanionNotificationListener.kt`](file:///a:/app/android/app/src/main/kotlin/com/aicompanion/app/ai_companion/companion/CompanionNotificationListener.kt#L36-L57)). ARIA Connect **must NOT** request SMS, Contacts, Accessibility, or broader Notification permissions.

---

## 6. Design System & Shared Widgets

- 4 theme presets (`solarForge` default dark, `abyssBloom` dark, `porcelainVoltage` default light, `velvetPlasma` dark) via [`design_system.dart`](file:///a:/app/lib/core/theme/design_system.dart#L1-L7) (`AriaThemeTokens.of(context)`, `AriaSpacing`, `AriaRadius`, `AriaMotion`).
- 14 shared widgets barrel-exported in [`shared_widgets.dart`](file:///a:/app/lib/shared/widgets/shared_widgets.dart#L1-L14); 7 additional widgets (`app_chat_bubble.dart`, `app_markdown_text.dart`, etc.) require direct imports.

---

## 7. MCP & Environment Readiness

- `supabase_mcp`: **Connected & Active** (`nsgaptdsxvbmzgnssbnp`, `ap-northeast-1`, Postgres `17.12.0.000`, `public` schema empty).
- `flutter_dart-mcp-server`: **Connected & Active** (`pub_dev_search`, `analyze_files`, `run_tests`).
- `figma_figma` & `canva_canva`: Configured, **unauthenticated** (awaiting user sign-in if needed).
- `Firebase MCP` & `Google Developer Knowledge MCP`: **Not installed** in local MCP config; local `firebase-tools` (`15.15.0`) + Firebase skills are available.
