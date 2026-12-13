# ARIA Connect — UI/UX Architecture

## 1. Design System Alignment

All ARIA Connect UI must use existing [`design_system.dart`](file:///a:/app/lib/core/theme/design_system.dart) tokens and [`shared_widgets.dart`](file:///a:/app/lib/shared/widgets/shared_widgets.dart) components—zero bespoke hardcoded colors:
- **4 Theme Presets Supported**: `solarForge`, `abyssBloom`, `porcelainVoltage`, `velvetPlasma` (`context.ariaTokens`, `context.ariaColors`, `context.ariaText`).
- **Layout & Accessibility**: `AriaSpacing`, `AriaRadius`, `>=48dp` touch targets (`AriaTouchTarget`), `AriaTypography.multilingualHeightBehavior` for English/Tamil/Hindi, `AriaMotion.isReducedMotion` respected, compact `360x640` at `1.3x` text scale overflow-free.
- **Shared Widgets Reused**: `AppCard`, `AppButton`, `AppStatusBadge`, `AppTextField`, `AppConfirmDialog`, `AppBottomSheet`, `AppEmptyState`, `AppChatBubble` (direct import), `AppSettingsSection`/`AppSettingsRow`/`AppToggleRow`.

---

## 2. Navigation Integration (`MainShell` & `GoRouter`)

Audit finding: `MainShell` (`main_shell.dart:157-240`) currently has **5 bottom navigation tabs** (`Companion`, `AI Chat`, `Voice`, `Memory`, `Settings`), and `routeContacts = '/contacts'` (`router.dart:235-241`) is orphaned. Material 3 `NavigationBar` strongly discourages >5 destinations.

**Recommended Placement (Non-Disruptive)**:
1. **Primary Entry**: Upgrade `/connect` (and alias/retire mock `/contacts`) as a dedicated full-screen hub pushed on `rootNavigatorKey`, reachable from:
   - A prominent **"ARIA Connect"** quick-access icon/pill button (with unread badge!) in the top app bar of `CompanionScreen` & `HomeScreen`.
   - A dedicated **"ARIA Connect & Friends"** top-level card in `SettingsScreen` (with live connection + unread/request count badge).
   - Deep-link from FCM notifications (`aria://connect/chat/<conv_id>` and `aria://connect/requests`).
2. **Optional Tab Swap (Post-Beta Consideration)**: If ARIA Connect becomes a primary daily tab, fold `Memory` into `Companion`/`Settings` so `NavigationBar` remains 5 tabs (`Companion`, `AI Chat`, `Connect`, `Voice`, `Settings`). For C1–C5, keeping the 5 existing shell tabs untouched guarantees zero regression to P10 UI tests.

---

## 3. Screen Inventory (`lib/features/connect/presentation/screens/`)

1. **`ConnectAuthGateScreen` / Sheet**:
   - Explains cloud opt-in vs offline privacy (`strictOnDeviceOnly` check).
   - "Continue with Google" primary CTA + Email/Password fallback.
   - Auto-generates and displays permanent `ARIA ID` on first login.
2. **`ConnectHubScreen`** (`/connect`):
   - Top bar: Search friends, QR Scan button, My ARIA ID Card button, Connect Settings gear.
   - Segmented tabs: **Chats** (unread badges, last message snippet decrypted locally, delivery status icon, bot-played badge) | **Friends** (online presence dot, Safety Number verified shield, quick emotion/chat actions) | **Requests** (incoming/outgoing with Accept/Reject/Cancel).
3. **`MyAriaIdScreen` / Sheet**:
   - Displays permanent `ARIA-XXXX-XXXX`, copy-to-clipboard button, system share sheet, and crisp QR code (`qr_flutter: 4.1.0`, BSD-3-Clause) encoding `aria://add/<aria_id>?ik=<short_fingerprint>`.
4. **`AddFriendScreen`**:
   - Search by exact `ARIA ID` (with format mask) + **"Scan Friend QR"** camera view (`flutter_zxing: 4.0.1` MIT or `mobile_scanner: 7.5.0` BSD-3-Clause) + optional 120-char intro note.
5. **`ConnectChatScreen`** (`/connect/chat/:conversationId`):
   - Reuses `AppChatBubble` visual language + reply-to swipe/quote bar.
   - Delivery receipt pills: `Queued` (clock) -> `Sent` (single check) -> `Delivered` (double check) -> `Read` (accent double check) -> `Spoken on ARIA Bot` (robot/wave icon).
   - **Emotional Signal Picker** (bottom bar / quick tray): Love (`F|love`), Happy (`F|happy`), Sad (`F|sad`), Crying (`F|crying`), Shy (`F|shy`), Playful (`F|playful`), Excited (`F|excited`), Miss You, Hug (sent as typed `emotion_signal` payloads).
   - **"Deliver to ARIA Bot" Toggle Chip**: Sends `deliver_to_bot: true` when recipient permits bot delivery; shows disabled tooltip if recipient turned bot delivery off.
   - AppBar actions: Verify Safety Number (QR/digits), Mute, Allow Bot Speak toggle, Block / Unfriend / Report menu.
6. **`ConnectSettingsScreen`** (`/connect/settings`):
   - Bot Delivery Policy (`Off`, `Ask via Notification`, `Auto-Speak from Friends`), Quiet Hours, Lock-Screen Preview Privacy, Battery Optimization Helper, Blocked Users List, and **"Delete Account & All Cloud Data"** (double-confirmed with re-auth).
