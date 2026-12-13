# ARIA Connect — Android Background & Battery Strategy

## 1. Android 14 / 15 Execution Constraints

From our verified Android 14/15 foreground service & power audit:
1. **No `dataSync` abuse**: Android 15 caps `FOREGROUND_SERVICE_DATA_SYNC` at **6 hours / 24h** and blocks launching it from `BOOT_COMPLETED`. Do **NOT** run a persistent chat socket in a `dataSync` service.
2. **Existing Services Preserved**:
   - `CompanionSyncService` (`foregroundServiceType="connectedDevice"`, ID `4101`) stays running **only** while connected/reconnecting to ESP32-C3 BLE.
   - `NavigationLocationService` (`foregroundServiceType="location"`, ID `4201`) stays running **only** during active P12/Google Maps navigation.
   - `ModelDownloadService` (`foregroundServiceType="dataSync"`) stays for large LLM/voice downloads only.
3. **No Permanent Chat Foreground Service**: Holding a 24/7 WebSocket open in a `remoteMessaging` foreground service drains battery, hits Supabase's 200-connection free-tier ceiling, and shows a permanent notification even when idle.

---

## 2. Dual-Mode Connectivity Lifecycle

```mermaid
stateDiagram-v2
    [*] --> Foreground: App Resumed
    Foreground --> Background: App Paused / Screen Off
    Background --> Foreground: User Opens App
    Background --> FcmWakeup: High-Priority FCM Data Push
    FcmWakeup --> Background: Decrypt + Notify + Receipt (< 8s)
    FcmWakeup --> BleBridge: If deliver_to_bot & CompanionSyncService Active
    BleBridge --> Background: Speak + F|<expr> + bot_played_at
```

### Foreground Mode
- Connect Supabase Realtime Private Broadcast (`inbox:<uid>` + active `conv:<id>`).
- Send periodic heartbeat/presence only while chat screen is open.
- Drain SQLCipher `outbox` immediately on message compose or network recovery.

### Background / Doze / App Standby Mode
- On `AppLifecycleState.paused`: cleanly unsubscribe & close Realtime WebSocket (preserves Supabase 200-connection quota + battery!).
- **Incoming Messages**: Supabase Edge Function sends **FCM High-Priority Data-Only Message** (`android.priority = "high"`). Android grants a temporary Doze allowlist window (~10 seconds) to `FirebaseMessagingService.onMessageReceived()`:
  1. Fetch ciphertext envelope via HTTPS (Supabase REST/RPC).
  2. Decrypt with Double Ratchet using SQLCipher + Keystore key.
  3. Persist to local SQLCipher DB.
  4. Send `delivered_at` receipt.
  5. Post local `NotificationCompat` (MessagingStyle) with sender name & message (or `"New message"` if user enabled Lock-Screen Privacy).
  6. If `deliver_to_bot == true` and `CompanionSyncService` is currently alive & BLE-connected (or user allowed background bot speech), trigger `TtsService` + `CompanionBleManager` `F|<expr>`!
- **Queued Outgoing Messages**: Schedule `WorkManager` `OneTimeWorkRequest` with `Constraints(NetworkType.CONNECTED)` + `OutOfQuotaPolicy.RUN_AS_NON_EXPEDITED_WORK_REQUEST` so offline messages send as soon as connectivity returns, even if the user closed ARIA.

---

## 3. OEM Battery Optimization (OnePlus / OxygenOS, Xiaomi, Samsung)

Because the user tests on a **OnePlus** device (and commercial customers use varied Android OEMs):
- Aggressive OEM task killers can suppress background FCM or `CompanionSyncService` if battery optimization is `"Optimize"`.
- **UX Pattern**:
  - In `ARIA Connect -> Bot & Notifications Settings`, provide a **one-tap Battery Optimization Status Check** (`PowerManager.isIgnoringBatteryOptimizations(packageName)`).
  - Never request `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` blindly on first launch (Play Store policy restricts it); instead show an inline rationale card when the user enables **"Auto-Speak Incoming Messages on ARIA Bot"** linking to standard `ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS`.

---

## 4. Play Protect & Permission Minimization

- Only add `POST_NOTIFICATIONS` (already declared at `AndroidManifest.xml:7`!) and standard `firebase_messaging` manifest receivers.
- Add **zero** invasive permissions (`READ_CONTACTS`, `READ_SMS`, `SYSTEM_ALERT_WINDOW`, `BIND_ACCESSIBILITY_SERVICE`).
- Leave `CompanionNotificationListener` completely isolated from ARIA Connect.
