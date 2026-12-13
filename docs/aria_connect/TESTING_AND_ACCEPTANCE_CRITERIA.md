# ARIA Connect — Testing & Acceptance Criteria

## 1. Automated Verification Matrix

| Layer | Test Suite / Tool | Required Coverage |
|---|---|---|
| **Static Analysis** | `flutter analyze --no-pub lib test integration_test` | **0 errors, 0 warnings** |
| **Crypto Unit Tests** | `test/connect_crypto_test.dart` | X3DH key agreement vectors, Double Ratchet send/recv ping-pong, out-of-order skipped keys (up to 100), AEAD tamper rejection, Safety Number determinism |
| **Local DB & Outbox** | `test/connect_local_db_test.dart` | SQLCipher open/rekey/wipe, FIFO outbox enqueue offline -> drain online, duplicate `client_msg_id` idempotency, cursor pagination |
| **Postgres & RLS (`pgTAP`)** | `supabase test db` (staging) | Blocked user cannot lookup/request/message; non-member cannot `SELECT`/`INSERT` `messages` or join `realtime.messages`; OPK `FOR UPDATE SKIP LOCKED` concurrency; monotonic receipt transitions |
| **UI & Accessibility** | `test/connect_ui_test.dart` | All 6 new screens across all 4 `AriaThemePreset`s at `360x640` + `1.3x` text scale + Reduced Motion with **0 `RenderFlex` overflows** and `>=48dp` targets |
| **BLE & Bot Delivery** | `CompanionProtocolTest.kt` + `test/connect_bot_delivery_test.dart` | `A|<0..100>` encoding, emotion mapping (`love`, `happy`, `sad`, `crying`, `hug`, `miss_you`), Navigation priority preemption, Tamil/Hindi/English `SpokenTextPreparer` + `bot_played_at` |
| **Regression Guard** | Existing 73 `test/*.dart` + Android unit tests | **100% pass rate** on AI Chat, Companion, Voice, Memory, BLE, and P12.7 MiniMap Navigation |

---

## 2. End-to-End Physical Device Acceptance Criteria (2 Phones + 1 ESP32-C3)

1. **Identity & Discovery**:
   - Device A & Device B sign in with Google/Email; each receives a unique `ARIA-XXXX-XXXX`.
   - Device A finds Device B via `ARIA ID` search and via QR scan; sends request -> B sees request -> accepts -> both appear as Friends.
2. **E2EE Messaging & States**:
   - A sends English/Tamil/Hindi message + reply + `love` signal to B.
   - Cloud `messages` row contains unreadable base64/bytea ciphertext only (verified in Supabase Table Editor).
   - A observes state progression: `Sent` -> `Delivered` (when B receives FCM/Realtime) -> `Read` (when B opens chat).
3. **Offline Queueing**:
   - Airplane mode ON on Device A -> send 5 messages -> close/reopen app -> Airplane mode OFF -> all 5 deliver in exact order with 0 duplicates.
4. **Background & Doze Wakeup**:
   - Device B screen locked & app swiped from recents -> A sends message -> B displays notification within 5 seconds using FCM high-priority wakeup (no persistent chat foreground service).
5. **Mobile-to-Robot Delivery**:
   - Device B paired to ESP32-C3 (`ARIA-Orbit`, `V|A` idle). A sends `"Happy anniversary!"` with `deliver_to_bot=true` and `love` emotion.
   - B speaks message aloud in configured voice/language, ESP32-C3 displays `love` then `talking` mouth animation, and A's message updates to `Spoken on ARIA Bot`.
   - While P12.7 Google Maps navigation is active on ESP32-C3, incoming message does **not** overwrite the live MiniMap OLED.
6. **Safety & Privacy**:
   - B blocks A -> A can no longer look up B, send messages, or trigger bot speech.
   - A triggers **Delete Account** -> auth user, cloud profile, friendships, and local SQLCipher DB are wiped cleanly.
   - Release APK signed with production keystore installs cleanly on physical OnePlus device without Play Protect regression.
