# ARIA Connect — Security Threat Model

## 1. Threat Actors & Trust Boundaries

| Actor | Capabilities | Assets at Risk |
|---|---|---|
| **Malicious User / Spammer** | Valid Supabase account, REST/RPC calls | ARIA ID enumeration, unsolicited friend/bot-TTS spam, oversized payloads |
| **Compromised Cloud / DBA** | Read access to Postgres 17 tables & Realtime logs | Message contents, relationship metadata, FCM push payloads |
| **Rogue Nearby BLE Device** | Proximity radio within 10–30m | Spoofing `ARIA-Orbit`, eavesdropping GATT writes (`F|<expr>`, `M|`) |
| **Stolen / Lost Phone** | Physical access (locked or unlocked) | Local SQLCipher DB, Double Ratchet keys, identity keys |
| **Google Play Protect / OS Scanner** | Static APK manifest & bytecode analysis | App installation / permission access on user phones |

---

## 2. STRIDE Matrix & Mitigations

| Threat | Target | Concrete Mitigation |
|---|---|---|
| **Spoofing** | ARIA ID lookup & sender identity | Cryptographic Ed25519 identity signature on signed prekeys + X3DH authentication; server-verified `auth.uid()` on every RPC; Safety Number QR verification between friends |
| **Tampering** | Message ciphertext & receipt states | AEAD (`AES-256-GCM` / `ChaCha20-Poly1305`) with Associated Data (`conversation_id \|\| sender_id \|\| server_seq` or `client_msg_id`) prevents ciphertext transplant; RLS + RPC prevent forging someone else's `read_at`/`bot_played_at` |
| **Repudiation** | Abuse / harassment reports | Immutable `reports` table + `audit_events` (`rate_limit_hits`, `block_events`) with server timestamps; client can optionally attach the decrypted evidence blob when submitting an abuse report |
| **Information Disclosure** | Message content in DB, FCM, or BLE | E2EE Double Ratchet ensures Supabase & FCM see **zero plaintext** (`FCM` sends wakeups with `{conv_id, msg_id}` only); BLE sends **only** `F|<expr>` & `A|<amp>` (never message text!) |
| **Denial of Service** | Free-tier DB/Realtime exhaustion & TTS spam | 16 KB `ciphertext` CHECK constraint; Postgres/Edge rate limits (`20 friend_requests/day`, `60 msgs/min`, `10 lookups/min`); recipient `bot_delivery_policy` + quiet hours + per-friend `allow_bot_speak` + cooldown (`>= 10s` between auto-spoken messages) |
| **Elevation of Privilege** | RLS bypass or `SECURITY DEFINER` abuse | All `SECURITY DEFINER` helpers live in `private` schema with `set search_path = ''`, explicit `(select auth.uid())` checks, and `REVOKE EXECUTE` from `anon`/`authenticated` |

---

## 3. Google Play Protect & Android Compliance

- **Root Cause Observed Earlier**: `CompanionNotificationListener` (`BIND_NOTIFICATION_LISTENER_SERVICE`) triggered Play Protect warnings when sideloaded (`BuildConfig.SYSTEM_MEDIA_SYNC_ENABLED`).
- **ARIA Connect Strict Rule**:
  - Do **NOT** add `READ_CONTACTS`, `READ_SMS`, `RECEIVE_SMS`, `CALL_PHONE`, `BIND_ACCESSIBILITY_SERVICE`, `SYSTEM_ALERT_WINDOW`, or `REQUEST_INSTALL_PACKAGES`.
  - Use **zero** phone-number scraping; discovery is strictly opt-in via `ARIA ID` or QR code.
  - Keep `CompanionNotificationListener` untouched and strictly scoped to `com.google.android.apps.maps` + `MediaSessionManager`.
  - Release builds **must** be signed with a proper release keystore + Play App Signing (replace `signingConfigs.getByName("debug")` in `build.gradle.kts:59`), and distributed via Google Play Store (closed/open testing -> production) to avoid Play Protect sideload heuristics.

---

## 4. `strictOnDeviceOnly` Privacy Contract

- Audit finding: ARIA markets 100% offline capability in onboarding and has `SearchSettings.strictOnDeviceOnly` (`settings_screen.dart:555-566`, `CompanionPreferences.kt:25`).
- Design rule: ARIA Connect is **explicitly opt-in**. If `strictOnDeviceOnly == true`, cloud auth/sync/FCM registration are disabled by default; enabling ARIA Connect prompts a clear one-time disclosure explaining what cloud metadata is transmitted (encrypted messages, friend graph, FCM token) vs what stays local (AI chats, memories, plaintexts).
