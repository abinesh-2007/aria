# ARIA Connect — Implementation Roadmap (Phases C1–C7)

**Rule**: Each phase has explicit entry/exit gates. Do **not** begin C1 until Phase C0 docs are approved by the user.

---

## Phase C1 — Foundations, Auth, Permanent ARIA ID & Local SQLCipher
- **Pubspec Additions**: `supabase_flutter: ^2.18.3`, `google_sign_in`, `sqflite_sqlcipher: ^3.4.1`, `flutter_secure_storage: ^11.2.0`, `cryptography: ^2.9.0`, `cryptography_flutter: ^2.3.4`.
- **Supabase Migration (`nsgaptdsxvbmzgnssbnp`)**: Create `private` schema, `profiles`, `devices`, signup trigger generating `ARIA-XXXX-XXXX`, RLS policies with `(select auth.uid())`, `lookup_profile_by_aria_id` RPC.
- **Auth & Privacy Gate**: Google Sign-In + Email/Password (with custom SMTP planned), `strictOnDeviceOnly` consent guard, migration bridge from hardcoded `'usr_1'` (`user_profile.dart`) to authenticated profile without breaking offline users.
- **Exit Gate**: User signs in, gets immutable `ARIA ID`, persists profile in SQLCipher + Supabase, `flutter analyze` & existing 73 test suites stay green.

## Phase C2 — Friend Graph, QR Sharing, Block & Report
- **Pubspec Additions**: `qr_flutter: ^4.1.0`, `flutter_zxing: ^4.0.1` (MIT, zero Play Services) or `mobile_scanner: ^7.5.0`.
- **Supabase Migration**: `friend_requests`, `friendships`, `blocks`, `reports`, rate-limited RPCs (`send_friend_request`, `respond_friend_request`, `unfriend_user`, `block_user`, `submit_report`).
- **UI**: `ConnectHubScreen`, `MyAriaIdScreen`, `AddFriendScreen`, Blocked Users list, deprecate/redirect mock `ContactsNotifier`.
- **Exit Gate**: Two real devices discover each other via `ARIA ID` and QR, exchange/accept/reject/cancel requests, block/unfriend works & blocks lookup/messaging.

## Phase C3 — E2EE Crypto Engine (X3DH + Double Ratchet)
- **Supabase Migration**: `prekey_bundles`, `one_time_prekeys`, atomic `claim_prekey_bundle` RPC (`FOR UPDATE SKIP LOCKED`).
- **Dart Crypto (`lib/core/connect/crypto/`)**: Ed25519 identity, X25519 X3DH, Double Ratchet, ChaCha20-Poly1305 AEAD, bounded skipped-key cache, Safety Number generator.
- **Exit Gate**: Passes Signal X3DH/Double Ratchet test vectors, forward secrecy & out-of-order decryption unit tests, zero plaintext stored in Postgres.

## Phase C4 — Real-Time Chat, Receipts, Offline Queue & Emotional Signals
- **Supabase Migration**: `conversations`, `conversation_members`, `messages` (16 KB cap, `server_seq` cursor), `message_receipts`, `realtime.broadcast_changes` trigger + `realtime.messages` RLS.
- **Client Sync**: Local SQLCipher `outbox` + WorkManager `NetworkType.CONNECTED` drain + foreground-only Private Broadcast + cursor catch-up.
- **UI**: `ConnectChatScreen` (text, emojis, replies, emotional signals, `queued`/`sent`/`delivered`/`read` states).
- **Exit Gate**: Offline send -> auto-sync on reconnect with idempotent deduplication; foreground sub-second delivery; 0 leaked background WebSockets.

## Phase C5 — FCM Background Wakeups & Android Power Compliance
- **Pubspec / Firebase**: `firebase_core: ^5.2.0`, `firebase_messaging: ^17.1.0`, `google-services.json` (FCM Spark plan only).
- **Edge Function**: `dispatch-push` (Deno) triggered on message/friend-request insert when recipient is backgrounded; uses Google service account OAuth2 against FCM HTTP v1 API.
- **Android**: Data-only push handler decrypting in background window, showing `NotificationCompat.MessagingStyle`, battery optimization helper UI.
- **Exit Gate**: Killed/Doze OnePlus device receives encrypted push notification in <5s with zero plaintext in FCM payload.

## Phase C6 — Mobile-to-Robot Bot Delivery & Lip-Sync Bridge
- **Kotlin Updates**: Add `encodeAmplitude` (`A|<0..100>`) to `CompanionProtocol.kt`; add `ConnectEmotionMapper` (resolving `CURIOUS`/`WINK` UI mismatch + mapping `hug`/`miss_you`); respect `NavigationSessionManager` priority.
- **Dart Bridge**: `BotDeliveryCoordinator` linking decrypted `deliver_to_bot` messages -> `SpokenTextPreparer` -> `TtsService` (`en`/`ta`/`hi`/mixed) + BLE `F|<expr>` & `A|<amp>` + `bot_played_at` receipt.
- **Exit Gate**: Sender sends Tamil/English/Hindi message with `love` emotion -> recipient phone speaks it on phone/BT speaker while ESP32-C3 shows heart eyes + talking mouth -> sender sees `Spoken on ARIA Bot`.

## Phase C7 — Account Deletion, Hardening, Play Signing & Launch Gate
- **Edge Function**: `delete-account` (auth purge + message scrub + local SQLCipher wipe).
- **Release Readiness**: Replace debug release signing in `build.gradle.kts:59` with release keystore; configure Custom SMTP; run `pgTAP` RLS tests, load tests, Play Protect pre-launch report on Google Play Console internal track.
- **Exit Gate**: Full security/privacy checklist signed off; zero regressions across all existing ARIA AI/Voice/BLE/Navigation suites.
