# ARIA Connect — System Architecture

## 1. Architectural Principles

1. **Additive Isolation**: ARIA Connect lives in `lib/features/connect/` + `lib/core/connect/`, preserving existing `CompanionChatNotifier` (`companion_conversations.json`), `AIChatNotifier` (`ai_chat_conversations.json`), Gemma local AI, and P12.7 MiniMap Navigation untouched.
2. **Offline-First & Strict-Privacy Respecting**: Respects ARIA's `SearchSettings.strictOnDeviceOnly` toggle. When offline-only mode is enabled, ARIA Connect explicitly pauses cloud sync/telemetry and warns the user before any network action.
3. **Zero-Knowledge Server**: The cloud stores encrypted ciphertext, minimal routing metadata, social graph edges, and public prekey bundles—never plaintext messages, media, or private keys.
4. **Free-Tier-Disciplined Realtime**: Never hold idle WebSocket channels open in background. Foreground = scoped Realtime Broadcast + Presence; Background = FCM high-priority data wakeup + WorkManager catch-up.

---

## 2. High-Level Topology

```mermaid
flowchart LR
    subgraph SenderDevice["Sender Android Device"]
        UI_S["Connect UI (Riverpod)"]
        E2EE_S["Crypto Engine (X3DH + Double Ratchet)"]
        DB_S["SQLCipher Local DB + Outbox"]
        BLE_S["BLE Companion Bridge (Optional)"]
    end

    subgraph Cloud["Cloud Control & Relay Plane"]
        AUTH["Supabase Auth (Google / Email)"]
        PG["Supabase Postgres 17 + RLS"]
        RT["Supabase Realtime (Private Broadcast)"]
        EF["Supabase Edge Functions (Deno)"]
        FCM["Firebase Cloud Messaging (HTTP v1)"]
    end

    subgraph RecipientDevice["Recipient Android Device"]
        FCM_R["FCM Native Receiver"]
        DB_R["SQLCipher Local DB"]
        E2EE_R["Crypto Engine"]
        TTS_R["Local TTS (TtsService)"]
        BLE_R["CompanionSyncService -> BLE"]
    end

    subgraph Bot["ESP32-C3 ARIA-Orbit"]
        OLED["128x64 SSD1306 OLED (Faces + Telemetry)"]
    end

    UI_S --> E2EE_S --> DB_S
    DB_S -->|HTTPS RPC / Edge| PG
    DB_S -->|Ephemeral Signal| RT
    PG -->|Trigger / Webhook| EF
    EF -->|Data Push| FCM
    FCM -->|Wakeup| FCM_R
    RT -->|Foreground Sync| DB_R
    FCM_R -->|Decrypt| E2EE_R --> DB_R
    E2EE_R -->|Bot Delivery| TTS_R
    E2EE_R -->|F|<expr> + A|<amp>| BLE_R -->|GATT b3a10002| OLED
```

---

## 3. Component Responsibilities

| Layer | Technology / Package | Responsibility |
|---|---|---|
| **Auth & Identity** | `supabase_flutter` (`2.18.3`, MIT) + `google_sign_in` + Custom SMTP | Authenticates user, binds permanent immutable `aria_id` (e.g. `ARIA-7K9M-2P4X`), manages device sessions |
| **Local Encrypted Store** | `sqflite_sqlcipher` (`3.4.1`, MIT) + `flutter_secure_storage` (`11.2.0`, BSD-3) | Stores decrypted message history, Double Ratchet session state, prekeys, offline outbox queue |
| **E2EE Cryptography** | `cryptography` + `cryptography_flutter` (`2.9.0` / `2.3.4`, Apache-2.0) | X25519 X3DH + Double Ratchet + AES-256-GCM / ChaCha20-Poly1305 + Ed25519 identity signatures |
| **Cloud Database** | Supabase Postgres 17 + Row-Level Security | Social graph (`friend_requests`, `friendships`, `blocks`), `messages` ciphertext envelope, receipts, key bundles |
| **Foreground Realtime** | Supabase Private Broadcast (`realtime.broadcast_changes` + client broadcast) | Sub-second message delivery, typing/emotional signal bursts, receipt updates while app is foregrounded |
| **Background Wakeup** | `firebase_core` (`5.2.0`) + `firebase_messaging` (`17.1.0`, BSD-3) | High-priority data-only FCM notifications sent via Supabase Edge Function using Google OAuth2 service account |
| **Phone-to-Bot Bridge** | Existing `CompanionSyncService` + `CompanionBleManager` + `TtsService` | Speaks decrypted incoming message via phone/BT Classic speaker, drives ESP32-C3 OLED `F|<expr>` + `A|<0..100>` |

---

## 4. End-to-End Message & Delivery State Flow

1. **Compose & Queue**: Sender types message or taps emotional signal -> `ConnectOutboxController` encrypts payload via Double Ratchet for each active recipient device -> writes `status = 'queued'` to local SQLCipher DB.
2. **Send**: When online, client invokes `send_message` RPC (or Edge Function) -> Postgres inserts `messages` row with `server_seq` -> returns `sent` timestamp.
3. **Notify**:
   - Postgres trigger calls `realtime.broadcast_changes(...)` on private topic `inbox:<recipient_uid>` for foreground listeners.
   - Edge Function `dispatch-push` sends FCM data-only payload `{type: "connect_msg", msg_id, conv_id}` to recipient's registered FCM tokens (zero plaintext in FCM!).
4. **Receive & Receipt**:
   - Recipient fetches ciphertext envelope, decrypts locally, persists to local SQLCipher, and updates `message_receipts` (`delivered_at`, then `read_at` when chat screen opens).
5. **Optional Bot Delivery**:
   - If sender enabled "Deliver to ARIA Bot" and recipient's bot-delivery policy allows it, recipient app enqueues `bot_delivery_jobs`, speaks via `TtsService` (`en`/`ta`/`hi`/mixed) on phone/BT speaker while sending `F|<expr>` + `A|<amp>` over BLE to ESP32-C3, and reports `bot_played_at`.

---

## 5. Offline-First Synchronization

- Outgoing messages always enter SQLCipher `outbox` first with a client-generated idempotency key (`client_msg_id` UUID).
- Connectivity restoration (`connectivity_plus` / Android `ConnectivityManager` + WorkManager `NetworkType.CONNECTED`) drains `outbox` in strict per-conversation FIFO order.
- Server `UNIQUE (conversation_id, sender_id, client_msg_id)` prevents duplicate inserts on retries.
