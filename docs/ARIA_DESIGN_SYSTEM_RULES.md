# ARIA — LIVING INTELLIGENCE: Design System Rules

> **Authoritative Design System Specification** for **ARIA** (`A:\app`) — an offline-first, private, multilingual Flutter + Android Kotlin AI Companion powered by on-device **LiteRT-LM (Gemma 4 E2B)**, **Whisper.cpp STT**, **Indic Tiny / Sherpa-ONNX / Android TTS**, **SearchMob** grounded retrieval, and **BLE ESP32-C3 ARIA-Orbit** hardware sync.
>
> Structured according to the **Figma MCP Design System Rules** architecture (7 sections) so designers, engineers, and UI agents build consistent, accessible, tactile interfaces from a single source of truth.

---

## 1. Token Definitions

All visual tokens live under `lib/core/theme/` (barrel export: `lib/core/theme/design_system.dart`) with backwards-compatible shims in `lib/app/theme/` (`app_colors.dart`, `app_theme.dart`, `theme_provider.dart`).

### 1.1 The 4 ARIA Living Intelligence Theme Presets

ARIA defines **four intentionally crafted themes** (`AriaThemePreset` in `lib/core/theme/aria_theme_preset.dart`), persisted via `ariaThemePresetProvider` (`lib/app/theme/theme_provider.dart`) to `/data/user/0/com.aicompanion.app.ai_companion/files/settings/theme_preset.json` (disk I/O automatically skipped under `FLUTTER_TEST` or non-Android).

| Token Role | **Solar Forge** *(Default Dark)* | **Abyss Bloom** *(Deep Ocean Dark)* | **Porcelain Voltage** *(Editorial Light)* | **Velvet Plasma** *(Midnight Velvet Dark)* |
|---|---|---|---|---|
| **Preset Enum** | `AriaThemePreset.solarForge` | `AriaThemePreset.abyssBloom` | `AriaThemePreset.porcelainVoltage` | `AriaThemePreset.velvetPlasma` |
| **Brightness** | `Brightness.dark` | `Brightness.dark` | `Brightness.light` | `Brightness.dark` |
| **Scaffold Background** | `#0B0E13` | `#061C1D` | `#F3F0E8` | `#16101E` |
| **Surface Lowest** | `#07090D` | `#041415` | `#FFFFFF` | `#100B16` |
| **Surface Low** | `#11151D` | `#092224` | `#F8F6F0` | `#1C1426` |
| **Elevated Surface (`surface`)** | `#171B24` | `#0C282A` | `#FCFBF7` | `#22192E` |
| **Surface High** | `#1F2532` | `#123336` | `#EAE6DC` | `#2B213A` |
| **Surface Highest** | `#283040` | `#1A4044` | `#DFD9CC` | `#352A47` |
| **Primary Accent (`primary`)** | `#FF7145` | `#55E9C7` | `#2F55E7` | `#F6A2DB` |
| **On Primary (`onPrimary`)** | `#1A0802` | `#02241D` | `#FFFFFF` | `#2C0D23` |
| **Primary Container** | `#3B1B11` | `#0E3D36` | `#DCE4FF` | `#46223C` |
| **On Primary Container** | `#FFDAD0` | `#B8FBE9` | `#0E1F63` | `#FFE0F4` |
| **Secondary Accent (`secondary`)** | `#C9F66C` | `#FFB979` | `#FC765D` | `#92F2E1` |
| **On Secondary (`onSecondary`)** | `#141F03` | `#2B1402` | `#290903` | `#052620` |
| **Secondary Container** | `#253210` | `#3E2813` | `#FFE1DA` | `#143B36` |
| **On Secondary Container** | `#E8FBB9` | `#FFE2C7` | `#5E180B` | `#C7FAF1` |
| **Primary Text (`onSurface`)** | `#F5F2E9` | `#F2F7F4` | `#1C2740` | `#FCF7FD` |
| **Secondary Text (`onSurfaceVariant`)** | `#AAB0B9` | `#9EB7B5` | `#556075` | `#B7AAC7` |
| **Outline / Hairline (`outlineVariant`)** | `#242B38` | `#173B3E` | `#DDD7C9` | `#322642` |
| **ARIA Core Glow (`coreGlow`)** | `#FFA57A` | `#9DF7E2` | `#6B8BFF` | `#FFD1F0` |
| **ARIA Core Body (`coreDark`)** | `#0E121A` | `#051819` | `#131E3A` | `#150E20` |

#### Contrast & Accessibility Verification (WCAG 2.1 AA Floor: >= 4.5:1 Normal Text, >= 3.0:1 Large Text / UI)
- **Solar Forge**: `#F5F2E9` on `#0B0E13` (~17.2:1) and on `#171B24` (~14.9:1); `#AAB0B9` on `#171B24` (~7.6:1); `#1A0802` on `#FF7145` (~7.3:1); `#141F03` on `#C9F66C` (~14.5:1).
- **Abyss Bloom**: `#F2F7F4` on `#061C1D` (~16.4:1) and on `#0C282A` (~13.9:1); `#9EB7B5` on `#0C282A` (~7.4:1); `#02241D` on `#55E9C7` (~11.8:1).
- **Porcelain Voltage**: `#1C2740` on `#F3F0E8` (~13.1:1) and on `#FCFBF7` (~14.5:1); `#556075` on `#FCFBF7` (~6.1:1); `#FFFFFF` on `#2F55E7` (~6.0:1).
- **Velvet Plasma**: `#FCF7FD` on `#16101E` (~17.4:1) and on `#22192E` (~14.6:1); `#B7AAC7` on `#22192E` (~7.2:1); `#2C0D23` on `#F6A2DB` (~9.5:1).

#### Semantic Status Tokens (`AriaThemeTokens` in `lib/core/theme/aria_theme_extensions.dart`)
Every theme exposes `AriaSemanticColor` tuples (`color`, `onColor`, `container`, `onContainer`) for `success`, `warning`, `error`, and `info`, plus `neutral`, `neutralContainer`, `subtleBorder`, `heroGradient`, `surfaceGradient`, `voiceActiveGradient`, `cardElevationShadowOpacity`, and ARIA Core material tokens (`corePrimary`, `coreSecondary`, `coreGlow`, `coreShadow`):

```dart
// lib/core/theme/aria_theme_extensions.dart
final tokens = context.ariaTokens; // resolves Theme.of(context).extension<AriaThemeTokens>()!
final colors = context.ariaColors; // resolves Theme.of(context).colorScheme
final text   = context.ariaText;   // resolves Theme.of(context).textTheme
```

#### Theme Switching & System Light/Dark Integration (`lib/app/app.dart` + `lib/app/theme/theme_provider.dart`)
```dart
// lib/app/app.dart (Living Intelligence theme wiring)
final themeMode = ref.watch(themeModeProvider);
final activePreset = ref.watch(ariaThemePresetProvider);
final activeDarkPreset = activePreset.isLight
    ? AriaThemePreset.solarForge
    : activePreset;

return MaterialApp.router(
  title: AppConstants.appName,
  debugShowCheckedModeBanner: false,
  theme: AriaTheme.forPreset(AriaThemePreset.porcelainVoltage),
  darkTheme: AriaTheme.forPreset(activeDarkPreset),
  themeMode: themeMode,
  themeAnimationDuration: AriaMotion.standard,
  themeAnimationCurve: AriaMotion.standardCurve,
  routerConfig: appRouter,
);
```
> **System Mode Contract**: Selecting `Porcelain Voltage` switches `themeMode` to `ThemeMode.light`; selecting `Solar Forge`, `Abyss Bloom`, or `Velvet Plasma` switches `themeMode` to `ThemeMode.dark`. Selecting `ThemeMode.system` automatically renders `Porcelain Voltage` in OS light mode and the user's preferred dark preset in OS dark mode.

---

### 1.2 Typography Tokens (`lib/core/theme/aria_typography.dart`)

- **Font Family**: `fontFamily: null` (platform system font) is **mandatory** so Android's offline **Noto Sans**, **Noto Sans Tamil**, and **Noto Sans Devanagari** fallback chain renders without missing glyphs or bundled multi-megabyte font bloat.
- **Indic Script Protection**: Every multilingual paragraph uses `AriaTypography.multilingualHeightBehavior` (`TextLeadingDistribution.even`, `applyHeightToFirstAscent: true`, `applyHeightToLastDescent: true`) and `AriaTypography.multilingualBody(style, isIndic: AriaTypography.containsIndicScript(text))` which elevates line height to `1.58` for Tamil (`U+0B80–U+0BFF`) and Devanagari (`U+0900–U+097F`) vowel signs (uyirmei / matras) across 1.0x–2.0x text scaling.

| TextTheme Role | Size (sp) | Line Height | Weight | Letter Spacing | Primary Usage |
|---|---|---|---|---|---|
| `displaySmall` | 30 | 1.32 | `w700` | -0.40 | Hero welcome headlines |
| `headlineMedium` | 24 | 1.34 | `w700` | -0.25 | Splash brand / major stage title |
| `headlineSmall` | 20 | 1.36 | `w600` | -0.15 | Empty states, Voice Studio state header, wizard titles |
| `titleLarge` | 18 | 1.38 | `w600` | 0.00 | AppBar titles, Dialog & BottomSheet titles |
| `titleMedium` | 16 | 1.40 | `w600` | 0.00 | Card headers, conversation names, section titles |
| `titleSmall` | 14 | 1.40 | `w600` | +0.05 | Settings section labels, attachment titles |
| `bodyLarge` | 16 | 1.48 | `w400` | 0.00 | Settings row titles, primary form inputs |
| `bodyMedium` | 15 | 1.45 *(1.58 Indic)* | `w400` | 0.00 | Chat message body, rationale text, help steps |
| `bodySmall` | 13 | 1.40 *(1.58 Indic)* | `w400` | 0.00 | Card subtitles, source snippets, timestamps |
| `labelLarge` | 14 | 1.35 | `w600` | +0.10 | Buttons, chips, primary interactive labels |
| `labelMedium` | 12 | 1.35 | `w500` | +0.15 | Nav labels, status strips, source domains |
| `labelSmall` | 11 | 1.35 | `w500` | +0.20 | Status pills (`AppStatusBadge`), citation tags `[1]` |

---

### 1.3 Spacing, Radii & Motion Tokens (`aria_layout.dart`, `aria_motion.dart`)

- **4dp Spatial Grid (`AriaSpacing` in `lib/core/theme/aria_layout.dart`)**:
  - `xxs = 2`, `xs = 4`, `sm = 8`, `md = 12`, `lg = 16`, `xl = 20`, `xxl = 24`, `xxxl = 32`
  - `pageHorizontalCompact = 16`, `pageHorizontalMedium = 24`, `minTouchTarget = 48`
- **Corner Radii (`AriaRadius` in `lib/core/theme/aria_layout.dart`)**:
  - `xs = 8`, `sm = 10`, `md = 12`, `lg = 16`, `xl = 20`, `xxl = 24`, `pill = 999`
  - Semantic presets: `card` (16), `button` (12), `input` (16), `dialog` (20), `sheet` (top 24), `badge` (999)
- **Motion & Tactile Primitives (`lib/core/theme/aria_motion.dart`)**:
  - Durations: `instant` (`0ms`), `fast` (`140ms`), `standard` (`220ms`), `emphasized` (`320ms`), `slow` (`450ms`)
  - Curves: `standardCurve` (`Curves.easeOutCubic`), `emphasizedCurve` (`Curves.easeInOutCubicEmphasized`), `decelerateCurve` (`Curves.easeOutQuart`)
  - Mandatory Reduced-Motion Guard: Always gate transitions via `AriaMotion.isReducedMotion(context)` (`MediaQuery.disableAnimationsOf(context)`), `AriaMotion.duration(context, ...)`, `AriaAnimatedSwitcher`, `AriaFadeSlideIn`, or `AriaAnimatedVisibility`.
  - Tactile Microinteractions:
    - `AriaTactileScale`: subtle `0.97` press deformation (`110ms` ease-out) + optional `HapticFeedback.selectionClick()` (auto-disabled under reduced motion).
    - `AriaFocusGlow`: smooth `180ms` animated primary hairline border + soft ambient elevation shadow on active input fields & chat composers.

---

## 2. Component Library & ARIA Core State Matrix

### 2.1 Reusable UI Kit (`lib/shared/widgets/`)

All base widgets are exported via `lib/shared/widgets/shared_widgets.dart`; domain-specialized widgets live alongside them in `lib/shared/widgets/`:

| Component | Source File | Variants / Key Props | Living Intelligence Contract |
|---|---|---|---|
| `AppButton` & `AppIconButton` | `lib/shared/widgets/app_button.dart` | `primary`, `secondary`, `outlined`, `tonal`, `ghost`, `danger`; `isLoading`, `compact`, `width` | Minimum `48dp` height, tactile `0.97` press scale, distinct `secondary` vs `tonal` elevation, multilingual `TextHeightBehavior`. |
| `AppCard` | `lib/shared/widgets/app_card.dart` | `outlined`, `elevated`, `tonal`, `hero`; `title`, `subtitle`, `leading`, `trailing`, `onTap` | Crisp 1px luminous hairline borders (`subtleBorder`), subtle elevation shadow in dark themes, `heroGradient` for spotlight cards. |
| `AppStatusBadge` | `lib/shared/widgets/app_status_badge.dart` | `online`, `standby`, `offline`, `localAI`, `preview`, `success`, `warning`, `error`, `info` | Pill radius (`999`), semantic container/onContainer WCAG AA contrast, optional leading dot or 13dp icon. |
| `AppSettingsSection`, `AppSettingsRow`, `AppToggleRow` | `lib/shared/widgets/app_settings_row.dart` | Grouped surface container, `>= 56dp` row height, icon badge, trailing value/badge/chevron | `AppToggleRow` must merge semantics cleanly as a switch (`toggled: value`) rather than nesting a `Switch` inside a button semantic node. |
| `AppTextField` | `lib/shared/widgets/app_text_field.dart` | M3 filled rounded (`16dp`), `AriaFocusGlow` focus transition, error/helper states | Even leading distribution (`TextLeadingDistribution.even`) so Indic cursor & text never clip. |
| `AppBottomSheet` & `showAppBottomSheet` | `lib/shared/widgets/app_bottom_sheet.dart` | Safe-area + keyboard `bottomSafeInset`, pinned footer, drag handle, max `0.88` viewport | Use for ALL modal flows (History, Attachments, Diagnostics, Memory Add/Edit, Notification Disclosure) instead of cramped `AlertDialog`s. |
| `AppConfirmDialog` | `lib/shared/widgets/app_confirm_dialog.dart` | `AppConfirmDialog.show(...)`, `isDestructive`, optional semantic circle icon | Destructive actions use `colorScheme.error` fill + explicit action verb (`Delete`, `Clear All`). |
| `AppEmptyState` & `AppErrorState` | `lib/shared/widgets/app_empty_state.dart` | Max width `400–420dp`, icon medallion or `AriaCore` slot, primary + secondary CTAs | Recoverable error states always include a human explanation + `Try Again` action. |
| `AppLoadingIndicator`, `AppSkeletonBox`, `AppSkeletonCard`, `AppSkeletonListTile` | `lib/shared/widgets/app_loading_indicator.dart` | Reduced-motion-safe animated shimmer collapsing to static container when `disableAnimations` is true | Use skeletons for async disk hydration (Memory, History, Models) instead of abrupt blank-to-content flashes. |
| `AppModelStatusPanel` & `AppDownloadProgressCard` | `lib/shared/widgets/app_model_status_panel.dart`, `app_download_progress_card.dart` | `compact` mode, metadata chips, `DownloadVisualState` (`idle`, `downloading`, `paused`, `verifying`, `completed`, `failed`) | Reflects real LiteRT-LM & `ModelDownloadService` state with Pause/Resume/Retry/Cancel controls. |
| `AppPermissionRationaleCard` | `lib/shared/widgets/app_permission_rationale_card.dart` | `PermissionCardStatus` (`notGranted`, `granted`, `permanentlyDenied`), `privacyNote` shield box | Mandatory before runtime Mic, Bluetooth, and Notification Access prompts. |
| `AppTooltipHelpTile` & `AppInfoTooltipButton` | `lib/shared/widgets/app_tooltip_help_tile.dart` | `HelpTileTone` (`info`, `tip`, `warning`, `privacy`), `expandable` | Action button minimum height MUST be `>= 48dp`; expandable container MUST expose `Semantics(expanded: _expanded, button: true)`. |
| `AppChatBubble` & `AppMarkdownText` | `lib/shared/widgets/app_chat_bubble.dart`, `app_markdown_text.dart` | User/Companion/Assistant bubbles, multimodal badges, collapsible `Sources (N)` accordion, Listen/Copy footer, zero-dependency Markdown (headings, tables, lists, blockquotes, code blocks) | Never render `Mock Demo •` on live Companion greetings; code block & inline code backgrounds MUST resolve from `Theme.of(context).colorScheme` / `AriaThemeTokens` (zero hardcoded `#141824` slate!). |
| `AppSearchStatusIndicator` | `lib/shared/widgets/app_search_status_indicator.dart` | Reflects all 8 `SearchExecutionState` values with Retry / Open SearchMob / Dismiss | Wrap Retry, Open SearchMob, and Dismiss controls in `AriaTouchTarget` (`>= 48dp`) with explicit tooltips. |
| `AppAttachmentPreview` & `showDocumentPreviewSheet` | `lib/shared/widgets/app_attachment_preview.dart` | Horizontal preview cards for Image, PDF (with page-range `RangeSlider`), TXT/MD, Video keyframes | Remove button MUST use `AriaTouchTarget` (`>= 48dp` hit zone around crisp 24dp visual badge). |
| `AppVoiceActivityIndicator`, `AppVoicePanel`, `AppVoiceTurnBanner`, `AppVoiceSettingsSheet` | `lib/shared/widgets/app_voice_*.dart` | Real mic waveform, active speaking/recording/transcribing bars, editable transcript preview, STT/TTS pack manager & speaker previews | Never fabricate mic amplitude or speaking bars when idle; all controls `>= 48dp`. |

---

### 2.2 Signature Interactive 3D ARIA Core (`lib/core/aria_core/` + `shaders/aria_core.frag`)

ARIA's visual signature is the **3D Living Intelligence Core** — a floating, sculptural, drag-to-rotate liquid-metal & gyroid-light sphere with 3D-projected gyroscopic orbital rings.

#### Architecture & Dual Render Engines
- **Prototype A (`lib/core/aria_core/aria_core_shader_prototype.dart` + `shaders/aria_core.frag`)**: Impeller/Skia GLSL Fragment Shader (`ui.FragmentProgram.fromAsset('shaders/aria_core.frag')`, 31 packed float uniforms: `uSize`, `uTime`, `uYaw`, `uPitch`, `uDeform`, `uGyroidSpeed`, `uGyroidScale`, `uAmplitude`, `uTokenPulse`, `uSearchScan`, `uSpeakPulse`, `uErrorMix`, `uLoadProgress`, `uQualitySteps`, `uIsLightTheme`, `uPrimary`, `uSecondary`, `uGlow`, `uCoreDark`, `uErrorColor`) overlaid with a `CustomPainter` for gyroscopic rings, source-discovery scan arcs, and token photon bursts.
- **Prototype B (`lib/core/aria_core/aria_core_mesh_prototype.dart` + `aria_core_math.dart`)**: Zero-shader pure Flutter Canvas 3D-projected subdivided geodesic/icosahedral lattice + multi-axis gyroscopic rings + volumetric specular shading. Serves as both benchmark baseline and automatic fallback for `reduced`/`staticFallback` modes, widget tests, and unsupported GPUs.
- **Production Widgets (`lib/core/aria_core/aria_core_widget.dart`)**: `AriaCore` (explicit state/props) and `LiveAriaCore` (automatically bound to `ariaCoreLiveStateProvider` or `ariaCoreLiveStateForModeProvider(AiMode)` + `ariaCoreQualityProvider` + `AriaCorePalette.fromColorScheme`).

#### Strict Honesty Rule (Zero Fake Telemetry)
`deriveAriaCoreLiveSnapshot` (`lib/core/aria_core/aria_core_state.dart`) binds **exclusively** to real providers:
- `amplitude` is non-zero **only** when `NativeAudioRecorder` is actively streaming microphone RMS (`hasLiveMicAmplitude == true`).
- `tokenPulseCount` increments **only** when `ModeChatState.isGenerating == true` and real tokens arrive from `GemmaEngine`.
- During `speaking`, because Android/Indic TTS does not expose live playback RMS, `hasLivePlaybackAmplitude` is explicitly `false` and the core renders a smooth, honest vocal-cadence pulse rather than a fake waveform.

#### 9-State ARIA Core Matrix (`AriaCoreVisualState`)

| `AriaCoreVisualState` | Real Trigger Source (Priority Order) | `deform` | `gyroidSpeed` | `gyroidScale` | `orbitSpeed` | `ringSpread` | `glowBoost` | Visual & Optical Behavior | Accessibility (`Semantics`) |
|---|---|---|---|---|---|---|---|---|---|
| **`listening`** | `voice.isRecording` or `conv.phase == listening` | `0.052` | `1.05` | `2.75` | `0.52` | `1.08` | `0.34` | Expands & ripples directly with real mic `amplitude` (`listeningGain: 1.0`); outward ring spread | `liveRegion: true`, `"Listening to your microphone"` |
| **`transcribing`** | `voice.isTranscribing`, `conv.phase == transcribing/preparing`, or `stopping` | `0.062` | `1.65` | `3.45` | `1.05` | `0.96` | `0.38` | Focused inward ring contraction + rapid gyroid harmonic lattice (`searchScan: 0.35`) | `liveRegion: true`, `"Transcribing speech on-device"` |
| **`searching`** | `chat.searchState == searchingWeb` | `0.054` | `1.30` | `3.60` | `0.95` | `1.14` | `0.45` | Outward source-discovery radar scan arcs (`searchScan: 1.0`) + wide orbital sweep | `liveRegion: true`, `"Discovering web sources"` |
| **`generating`** | `chat.isGenerating` with `tokenCount > 0` | `0.066` | `1.95` | `3.30` | `1.18` | `1.06` | `0.55` | High-velocity internal plasma waves + decaying photon pulse bursts (`uTokenPulse`) on every real token chunk | `liveRegion: true`, `"Streaming response tokens"` |
| **`thinking`** | `chat.isGenerating` (`tokenCount == 0`) or `conv.phase == thinking` | `0.072` | `1.45` | `3.15` | `0.88` | `1.02` | `0.42` | Deep organic liquid-metal deformation with focused inner luminance while prefilling prompt | `liveRegion: true`, `"Preparing a response"` |
| **`speaking`** | `voice.isTtsSpeaking`, `voice.isSpeaking`, or `conv.phase == speaking` | `0.056` | `1.10` | `2.55` | `0.56` | `1.05` | `0.32` | Smooth harmonic vocal-cadence breathing (`speakCadence: 1.0`, `uSpeakPulse`); never fakes RMS | `liveRegion: true`, `"Speaking response aloud"` |
| **`modelLoading`** | `modelState.isLoading` or `modelState.isDownloading` | `0.048` | `1.15` | `2.95` | `0.72` | `0.94` | `0.22` | Calibrated assembly rings (`uLoadProgress` bound to real download ratio or indeterminate orbit) | `liveRegion: true`, `"Loading local AI model"` |
| **`error`** | `VoiceTurnPhase.error/missingModel`, mic/playback error, or `ModelReadinessStatus.loadFailed` | `0.044` | `0.38` | `4.10` | `0.12` | `0.92` | `0.12` | Damped slow motion, compressed rings, semantic error tint mix (`errorMix: 1.0`, `uErrorColor`) | `liveRegion: true`, `"Action required"` + error detail |
| **`idle`** | Default calm ready state | `0.032` | `0.55` | `2.35` | `0.24` | `1.00` | `0.00` | Serene low-amplitude obsidian/metallic breathing drift; responds smoothly to touch drag-to-rotate (`uYaw`/`uPitch`) | `"ARIA is ready"` (non-intrusive) |

#### Size Presets & Performance Quality Tiers

| `AriaCoreSizePreset` | Diameter | Orbital Rings | Subdivisions | Recommended Placement |
|---|---|---|---|---|
| `heroLarge` | `220 dp` | 3 | 2 | Companion empty/ambient hero centerpiece |
| `immersiveVoice` | `256 dp` | 3 | 2 | Voice Studio center stage |
| `compactChat` | `56 dp` | 2 | 1 | Companion & AI Chat AppBar live intelligence orb |
| `lightweightOnboarding` | `168 dp` | 2 | 2 | Splash, Onboarding Wizard, Settings Appearance Studio |

| `AriaCoreQuality` | Shader Steps | Frame Interval | Engine | Battery / Accessibility Profile |
|---|---|---|---|---|
| `high` | 34 | 0 ms (60 FPS) | Prototype A (GLSL) | Flagship GPUs, full volumetric specular depth |
| `balanced` *(Default)* | 18 | 0 ms (60 FPS) | Prototype A (GLSL) | Everyday mobile balance of fidelity & thermals |
| `reduced` | 0 | 33 ms (~30 FPS) | Prototype B (Canvas 3D Mesh) | Zero shader GPU load, low thermal/battery impact |
| `staticFallback` | 0 | 0 ms (0 ticks) | Prototype B (Single Paint) | Zero-ticker emblem; auto-engaged under OS Reduced Motion (`MediaQuery.disableAnimationsOf`) |

#### Concrete Usage Snippet
```dart
// Mode-bound live 3D Core in CompanionScreen or VoiceStudioScreen
import 'package:ai_companion/core/ai/ai_mode.dart';
import 'package:ai_companion/core/aria_core/aria_core_state.dart';
import 'package:ai_companion/core/aria_core/aria_core_widget.dart';

final snapshot = ref.watch(ariaCoreLiveStateForModeProvider(AiMode.companion));
final quality = ref.watch(ariaCoreQualityProvider);

AriaCore(
  visualState: snapshot.state,
  sizePreset: AriaCoreSizePreset.immersiveVoice,
  quality: quality,
  palette: AriaCorePalette.fromColorScheme(Theme.of(context).colorScheme),
  amplitude: snapshot.amplitude,
  tokenPulseCount: snapshot.tokenPulseCount,
  modelLoadProgress: snapshot.modelLoadProgress,
  interactive: true,
  semanticLabel: snapshot.statusLabel,
)
```

---

## 3. Frameworks & Libraries

Verified directly from `A:\app\pubspec.yaml` and `A:\app\android\app\build.gradle.kts`:

| Layer | Technology / Package | Exact Version | Design System Role & Rules |
|---|---|---|---|
| **UI Framework** | Flutter SDK / Material 3 (`useMaterial3: true`) | Dart `^3.10.8` | Zero external UI kit packages; all design tokens & widgets authored natively in Dart. |
| **State Management** | `flutter_riverpod` | `^3.3.2` | Riverpod 3 `NotifierProvider` / `Provider`. **Mandatory rules**: (1) Use `.select()` in outer Scaffolds so 48ms streaming tokens never rebuild chrome; (2) Guard every async `state = ...` assignment with `if (!ref.mounted) return;`; (3) Cancel all streams/timers in `ref.onDispose`. |
| **Navigation** | `go_router` | `^17.5.0` | `StatefulShellRoute.indexedStack` preserving chat scroll & native LiteRT-LM sessions across all 5 tabs; root-pushed modal/detail screens via `parentNavigatorKey: rootNavigatorKey`. Always `context.push(AppConstants.routeModelManager)` (never `context.go`) so Back stack stays intact. |
| **3D Shaders & Graphics** | Flutter Impeller + `dart:ui` `FragmentProgram` + `CustomPainter` | Built-in SDK | GLSL 460 (`#include <flutter/runtime_effect.glsl>`) compiled AOT by Flutter into Impeller/SkSL (`shaders/aria_core.frag`) with pure-Canvas fallback (`aria_core_mesh_prototype.dart`). **No third-party WebGL/Unity/Lottie packages.** |
| **On-Device LLM** | `com.google.ai.edge.litertlm:litertlm-android` | `0.19.0` | Driven via `GemmaPlatformChannel.kt` (`com.aicompanion.app/ai_engine`, `ai_stream`) with `AdaptiveModelLifecycleManager` & `DeviceResourceMonitor`. |
| **Offline Speech (STT/TTS)** | `whisper.cpp` (C++17 JNI), `onnxruntime-android` (`1.20.0`), `sherpa_onnx` (`^2.0.1`), Android `TextToSpeech` | Native + `^2.0.1` | Driven via `AudioPlatformChannel.kt` (`com.aicompanion.app/audio_foundation`, `audio_events`). |
| **Multimodal Processing** | `image_picker` (`^1.2.3`), `image` (`^4.13.1`), `syncfusion_flutter_pdf` (`^33.2.13`), `path_provider` (`^2.1.6`) | Verified | Local image normalization, PDF/TXT extraction + page-range preview, native video keyframe extraction (`VideoPlatformChannel.kt`). |
| **BLE Hardware Sync** | Android BluetoothGatt + `NotificationListenerService` | Android minSdk 26 | `CompanionPlatformChannel.kt` (`com.aicompanion.app/companion`, `companion_stream`) syncing battery, media, and OLED expressions to ESP32-C3 ARIA-Orbit. |

---

## 4. Asset Management

### 4.1 Registered Assets & Shaders (`A:\app\pubspec.yaml`)
- **Fragment Shader**: Register under `flutter:` in `pubspec.yaml`:
  ```yaml
  flutter:
    uses-material-design: true
    shaders:
      - shaders/aria_core.frag
  ```
- **No Heavy Raster/Lottie Bundles**: ARIA intentionally avoids shipping large PNG/WebP illustrations or Lottie JSONs. All brand visuals are procedural (GLSL shader + vector `CustomPainter` + Material icons) to preserve APK budget for native AI libraries (`libonnxruntime.so`, `whisper.cpp`).

### 4.2 Android Native Launch & Launcher Assets (`android/app/src/main/res/`)
- Launcher mipmaps: `mipmap-{mdpi,hdpi,xhdpi,xxhdpi,xxxhdpi}/ic_launcher.png`
- Launch drawables & themes: `drawable/launch_background.xml`, `drawable-v21/launch_background.xml`, `values/styles.xml`, `values-night/styles.xml` (align dark launch canvas with Solar Forge Obsidian `#0B0E13` to prevent cold-start flash).
- Network security config: `xml/network_security_config.xml` (allows local `127.0.0.1` SearchMob loopback cleanly).

### 4.3 On-Device Persistence & Offline Model Assets
- **Local JSON Settings Directory**: `/data/user/0/com.aicompanion.app.ai_companion/files/settings/`
  - `theme_mode.json` (`ThemeModeNotifier`)
  - `theme_preset.json` (`AriaThemePresetNotifier`)
  - `aria_core_quality.json` (`AriaCoreQualityNotifier`)
  - `onboarding_state.json` (`OnboardingSetupNotifier`)
  - `user_profile.json` (`CurrentUserNotifier`)
  - `voice_settings_*.json` (`VoiceSettingsRepository`)
  - **Mandatory Test Guard**: Every JSON notifier MUST skip filesystem I/O when `!Platform.isAndroid || Platform.environment.containsKey('FLUTTER_TEST')`.
- **On-Device Model & Speech Pack Storage**:
  - LiteRT-LM models: `/data/user/0/com.aicompanion.app.ai_companion/files/models/*.litertlm`
  - Conversations: `/data/user/0/com.aicompanion.app.ai_companion/files/conversations/{companion,ai_chat}_conversations.json`
  - Memory store: Local JSON via `MemoryRepository` (`lib/core/memory/memory_repository.dart`)
- **Fonts**: Zero bundled `.ttf` fonts; relies exclusively on Android's pre-installed Noto family (`Noto Sans`, `Noto Sans Tamil`, `Noto Sans Devanagari`) for 100% offline multilingual coverage.

---

## 5. Icon System

### 5.1 Style Rules
- **Primary Family**: Flutter's built-in **Material Rounded** (`Icons.*_rounded`) for active, selected, primary action, and status icons (`uses-material-design: true`).
- **Inactive / Secondary Pairing**: Pair `Icons.*_outlined` (unselected) with `Icons.*_rounded` (selected) across `MainShell` navigation destinations and toggle states.
- **No Mixed Icon Families**: Do NOT mix `CupertinoIcons` with Material icons in Android UI chrome (keep `cupertino_icons` only as framework fallback).

### 5.2 Sizing Scale & Badge Containers
- **13–14dp**: Inline micro-icons inside `AppStatusBadge`, citation external link indicator (`Icons.open_in_new_rounded`), diagnostic chips.
- **16–18dp**: `ActionChip`/`ChoiceChip` avatars, `AppButton` leading icons, search indicator icons, message footer actions (`volume_up_outlined`, `content_copy_rounded`).
- **20–22dp**: `AppBar` actions, `AppSettingsRow` icon badges (inside `36x36dp` rounded `AriaRadius.sm` tinted container), `NavigationBar` destinations.
- **24–28dp**: Dialog headers, BottomSheet header badges (`40x40dp` `primaryContainer`), feature card medallions.
- **36–48dp**: Empty/Error state icons (`AppEmptyState`, `AppErrorState`).

### 5.3 Canonical Feature Icon Registry

| Domain / Destination | Unselected / Outlined | Selected / Active (Rounded) |
|---|---|---|
| Companion (Tab 0) | `Icons.auto_awesome_outlined` | `Icons.auto_awesome_rounded` |
| AI Chat (Tab 1) | `Icons.forum_outlined` | `Icons.forum_rounded` |
| Voice Studio (Tab 2) | `Icons.graphic_eq_outlined` | `Icons.graphic_eq_rounded` |
| Memory (Tab 3) | `Icons.psychology_alt_outlined` | `Icons.psychology_alt_rounded` |
| Settings (Tab 4) | `Icons.tune_outlined` | `Icons.tune_rounded` |
| AI Models / Engine | `Icons.memory_outlined` | `Icons.memory_rounded` |
| Web Search / Citations | `Icons.travel_explore_outlined` | `Icons.travel_explore_rounded` |
| Bluetooth / ARIA-Orbit | `Icons.bluetooth_outlined` | `Icons.bluetooth_connected_rounded` |
| Privacy / On-Device Shield | `Icons.shield_outlined` | `Icons.verified_user_rounded` |
| Appearance / Themes | `Icons.palette_outlined` | `Icons.palette_rounded` |
| Setup Guide / Help | `Icons.help_outline_rounded` | `Icons.menu_book_rounded` |

### 5.4 Icon Accessibility & Consistency Rules
1. Every icon-only control MUST use `AppIconButton` or `AriaTouchTarget` (`minSize: 48dp`) with a non-empty `tooltip` and clear `semanticLabel`.
2. Decorative icons paired with visible text labels should not introduce redundant screen-reader labels.
3. Companion avatar mapping MUST be shared from a single helper (fixing the verified drift between `CompanionCustomizationScreen` and `CompanionScreen` for `'Abstract Energy Sphere'`).

---

## 6. Styling & Responsive Approach

### 6.1 Breakpoints & Adaptive Layout (`lib/core/theme/aria_layout.dart`)

| `AriaWindowSizeClass` | Width Threshold | Horizontal Gutter | Navigation Chrome | Content Max Width |
|---|---|---|---|---|
| `compact` | `< 600 dp` | `16 dp` (`pageHorizontalCompact`) | Bottom `NavigationBar` (elevated luminous dock) | Full width minus `32dp` gutters |
| `medium` | `600 – 839 dp` | `24 dp` (`pageHorizontalMedium`) | Adaptive `NavigationRail` (`extended: false`) | `720 dp` centered via `AriaSafeContent` |
| `expanded` | `>= 840 dp` | `32 dp` (`AriaSpacing.xxxl`) | Adaptive `NavigationRail` (`extended: true`) | `720 dp` forms / `880 dp` chat workspaces |

### 6.2 Safe-Area, Keyboard & Touch Target Rules
- **Safe Insets**: Wrap scrollable content in `AriaSafeContent` (or `SafeArea`) and pad bottom sheets/composers with `AriaLayout.bottomSafeInset(context, extra: ...)` so Android gesture bars and IME keyboards never clip interactive controls.
- **48dp Minimum Touch Target Floor**: Every interactive element — including compact chips, attachment remove buttons (`AppAttachmentPreview`), search retry/dismiss actions (`AppSearchStatusIndicator`), and help tile action buttons (`AppTooltipHelpTile`) — MUST guarantee `>= 48x48dp` via `AriaTouchTarget` or `ButtonStyle.minimumSize`. Never apply `VisualDensity.compact` in a way that shrinks tap targets below `48dp`.
- **Multilingual & Dynamic Text Scaling (1.0x–2.0x)**:
  - Never use fixed-height containers (`height: 56`) around text rows; always use `ConstrainedBox(minHeight: 56)`.
  - Never put un-wrapped multi-column `Row`s next to long labels without `Expanded` / `Flexible` or `LayoutBuilder` stacking fallback (e.g., `constraints.maxWidth < 420`).
  - Always attach `textHeightBehavior: AriaTypography.multilingualHeightBehavior` to user-visible prose.

### 6.3 Token Discipline & Styling Lint Rules
1. **Zero Hardcoded Hex Colors in Features or Shared Widgets**: All colors MUST come from `Theme.of(context).colorScheme` (`context.ariaColors`) or `AriaThemeTokens.of(context)` (`context.ariaTokens`). Code blocks (`AppMarkdownText`) must derive their surface from `colorScheme.surfaceContainerLowest` / `surfaceContainerHigh` + `onSurface` rather than hardcoded `#141824`.
2. **Surface Depth Hierarchy**: Use tonal elevation (`surfaceContainerLowest` -> `surfaceContainerLow` -> `surface` -> `surfaceContainerHigh` -> `surfaceContainerHighest`) paired with crisp 1px `tokens.subtleBorder` hairlines rather than heavy blurred drop shadows.
3. **Reduced-Motion Compliance**: Any continuous ticker (`AriaCore`, `AppVoiceActivityIndicator`, `AppSkeletonBox`) or route/visibility transition MUST inspect `AriaMotion.isReducedMotion(context)` and immediately collapse to static/instant rendering when enabled.

---

## 7. Feature Project Structure

ARIA follows a **feature-first modular Flutter architecture** with strict ownership boundaries separating Design System, 3D Core Engine, Domain Core, Shared UI Kit, Feature Modules, and Android Native Platform Channels:

```text
A:\app\
├── pubspec.yaml                              # Dependencies + `flutter: shaders: - shaders/aria_core.frag`
├── shaders/
│   └── aria_core.frag                        # GLSL 460 3D raymarched sculptural ARIA Core shader
├── docs/
│   ├── ARIA_DESIGN_SYSTEM_RULES.md           # This canonical design system specification
│   └── ARIA_DEVELOPER_SETUP.md               # Build, emulator, sideload & platform channel guide
├── lib/
│   ├── main.dart                             # Bootstrap: WidgetsFlutterBinding, GlobalErrorHandler, ProviderScope
│   ├── app/
│   │   ├── app.dart                          # AICompanionApp: 4-theme MaterialApp.router + lifecycle observer
│   │   ├── router.dart                       # GoRouter + StatefulShellRoute (5 tabs) + root sub-routes
│   │   └── theme/                            # ThemeModeNotifier, AriaThemePresetNotifier, AppColors/AppTheme shims
│   ├── core/
│   │   ├── aria_core/                        # Signature 3D ARIA Core engine & state binding
│   │   │   ├── aria_core_state.dart          # 9 visual states, 4 size presets, 4 quality tiers, live snapshot providers
│   │   │   ├── aria_core_math.dart           # 3D projection, icosahedral geodesic subdivision, rotation helpers
│   │   │   ├── aria_core_shader_prototype.dart # Prototype A: GLSL FragmentProgram + orbital CustomPainter
│   │   │   ├── aria_core_mesh_prototype.dart   # Prototype B: Pure-Canvas 3D geodesic mesh + fallback renderer
│   │   │   └── aria_core_widget.dart         # Production `AriaCore` & `LiveAriaCore` widgets
│   │   ├── theme/                            # Authoritative Living Intelligence Design System
│   │   │   ├── aria_theme_preset.dart        # 4 Theme Presets (Solar Forge, Abyss Bloom, Porcelain Voltage, Velvet Plasma)
│   │   │   ├── aria_colors.dart              # Complete palette constants & WCAG AA token sets
│   │   │   ├── aria_theme.dart               # `AriaTheme.forPreset(...)`, `lightTheme`, `darkTheme`
│   │   │   ├── aria_theme_extensions.dart    # `AriaThemeTokens` ThemeExtension + BuildContext getters
│   │   │   ├── aria_typography.dart          # Multilingual EN/TA/HI TextTheme & Indic script helpers
│   │   │   ├── aria_layout.dart              # `AriaSpacing`, `AriaRadius`, `AriaLayout`, `AriaTouchTarget`, `AriaSafeContent`
│   │   │   ├── aria_motion.dart              # Motion tokens, reduced-motion wrappers, `AriaTactileScale`, `AriaFocusGlow`
│   │   │   └── design_system.dart            # Barrel export for all theme tokens
│   │   ├── ai/                               # ModeChatState, prompts, conversation_repository, emotion/language detectors
│   │   ├── constants/app_constants.dart      # App branding & canonical route constants
│   │   ├── errors/                           # Sealed AppException hierarchy + GlobalErrorHandler
│   │   ├── logging/app_logger.dart           # Structured tagged logger
│   │   ├── memory/                           # MemoryManager, privacy filter, extractor, conflict revision store
│   │   ├── multimodal/                       # Image, PDF/TXT/MD, and video keyframe services
│   │   ├── search/                           # SearchMob/composite providers, intent router, evidence & answer guard
│   │   ├── services/                         # GemmaEngine (LiteRT-LM), AndroidBackgroundDownloadService
│   │   ├── utils/                            # PlatformInfo, SafeUrlLauncher
│   │   └── voice/                            # Whisper.cpp STT, Indic Tiny/Sherpa/Android TTS, voice packs & turns
│   ├── shared/
│   │   ├── models/                           # ChatMessage, UserProfile
│   │   ├── providers/shared_providers.dart   # Persisted currentUserProvider
│   │   └── widgets/                          # 21 reusable UI components + shared_widgets.dart barrel
│   └── features/
│       ├── navigation/presentation/main_shell.dart            # 5-tab StatefulNavigationShell host
│       ├── companion/presentation/{controllers,screens}/      # Tab 0: CompanionScreen + CompanionChatNotifier
│       ├── ai_chat/presentation/{controllers,screens}/        # Tab 1: AIChatScreen + AIChatNotifier
│       ├── voice/presentation/screens/voice_studio_screen.dart# Tab 2: VoiceStudioScreen
│       ├── memory/presentation/screens/memory_manager_screen.dart # Tab 3: MemoryManagerScreen
│       ├── settings/presentation/screens/                     # Tab 4: SettingsScreen, ProfileScreen, CompanionCustomizationScreen
│       ├── ai_models/{data,domain,presentation}/              # Root `/models`: ModelManagerScreen & controller
│       ├── onboarding/presentation/{controllers,screens,widgets}/ # `/splash`, `/onboarding`, `/setup`
│       ├── robot/{data,domain,presentation}/                  # `/settings/bluetooth-companion`: BluetoothCompanionScreen
│       ├── help/presentation/screens/setup_help_screen.dart   # Root `/help`: Offline guide & troubleshooting
│       └── {home,ai_tools,contacts}/                          # Secondary/legacy routes outside primary 5-tab shell
└── android/app/src/main/kotlin/com/aicompanion/app/ai_companion/
    ├── MainActivity.kt                       # Registers & tears down all 8 native platform channels
    ├── GemmaPlatformChannel.kt (+ Engine/Lifecycle/Monitor/Coalescer)
    ├── DocumentPlatformChannel.kt, VideoPlatformChannel.kt, SystemPlatformChannel.kt
    ├── download/                             # ModelDownloadPlatformChannel + foreground ModelDownloadService
    ├── voice/                                # AudioPlatformChannel + WhisperCpp/IndicTiny/NativeAndroidTts/Recorder/Player
    └── companion/                            # CompanionPlatformChannel + BLE GATT + NotificationListenerService
```

### Verification Commands (Mandatory Gate Before Shipping UI Changes)
```powershell
# 1. Static analysis across entire app & tests
dart analyze lib/ test/

# 2. Design system, ARIA Core benchmark & UI regression tests
flutter test test/aria_core_benchmark_test.dart test/aria_p10_redesign_ui_test.dart test/widget_test.dart --no-pub

# 3. Full regression test suite
flutter test test/ --no-pub -j 2
```
