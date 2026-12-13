# ARIA Connect — Database Design (Supabase Postgres 17 + Local SQLCipher)

**Verified Target**: Supabase Project `nsgaptdsxvbmzgnssbnp` (`ap-northeast-1`, Postgres `17.12.0.000`, `public` schema currently empty).  
**Important Extension Finding**: `pg_uuidv7` is **not** available in `list_extensions` on `nsgaptdsxvbmzgnssbnp`. Therefore, we use `gen_random_uuid()` (built-in) for opaque entity IDs and `bigint generated always as identity` for high-volume sequential ordering (`messages.server_seq`, `audit_events.id`) per Supabase Postgres Best Practices.

---

## 1. Entity Relationship Overview

```mermaid
erDiagram
    profiles ||--o{ devices : owns
    profiles ||--o{ prekey_bundles : publishes
    profiles ||--o{ one_time_prekeys : publishes
    profiles ||--o{ friend_requests : sends_or_receives
    profiles ||--o{ friendships : participates
    profiles ||--o{ blocks : blocks
    conversations ||--o{ conversation_members : has
    conversations ||--o{ messages : contains
    messages ||--o{ message_receipts : tracks
    messages ||--o{ bot_delivery_jobs : triggers
```

---

## 2. Core Postgres Schema (`public` + `private` schemas)

### 2.1 `public.profiles` & Permanent ARIA ID
- `id uuid primary key references auth.users(id) on delete cascade`
- `aria_id text unique not null` — immutable permanent handle, format `ARIA-[A-Z2-9]{4}-[A-Z2-9]{4}` (excludes ambiguous `0/O/1/I/L`; 32^8 = 1.1 trillion space), generated server-side in `SECURITY DEFINER` signup trigger using `pgcrypto` `gen_random_bytes`.
- `display_name text not null check (char_length(display_name) between 1 and 40)`
- `avatar_preset text not null default 'orb'`
- `preferred_language text not null default 'en' check (preferred_language in ('en','ta','hi','auto'))`
- `bot_delivery_policy text not null default 'friends_ask' check (bot_delivery_policy in ('off','friends_ask','friends_auto'))`
- `discoverable_by_id boolean not null default true`
- `deleted_at timestamptz` (for GDPR/account deletion grace window before hard purge)
- `created_at timestamptz not null default now()`, `updated_at timestamptz not null default now()`

### 2.2 `public.devices` (Multi-Device E2EE + FCM)
- `id uuid primary key default gen_random_uuid()`
- `user_id uuid not null references public.profiles(id) on delete cascade`
- `device_label text not null`
- `identity_pub_ed25519 bytea not null` (32 bytes)
- `identity_pub_x25519 bytea not null` (32 bytes)
- `fcm_token text` (nullable when user disables push or is offline-only)
- `has_ble_bot boolean not null default false`
- `last_seen_at timestamptz not null default now()`
- `revoked_at timestamptz`
- Index: `devices_user_active_idx on public.devices (user_id) where revoked_at is null`

### 2.3 `public.prekey_bundles` & `public.one_time_prekeys`
- `prekey_bundles`: `(device_id uuid primary key references public.devices(id) on delete cascade, user_id uuid not null, signed_prekey_id int not null, signed_prekey_pub bytea not null, signed_prekey_sig bytea not null, updated_at timestamptz not null default now())`
- `one_time_prekeys`: `(id bigint generated always as identity primary key, device_id uuid not null references public.devices(id) on delete cascade, key_id int not null, prekey_pub bytea not null, claimed_at timestamptz, unique (device_id, key_id))`
- Claiming an OPK MUST be atomic via `SECURITY DEFINER` RPC `claim_prekey_bundle(target_user_id uuid)` using `FOR UPDATE SKIP LOCKED` so two senders never claim the same one-time prekey.

### 2.4 Social Graph (`friend_requests`, `friendships`, `blocks`, `reports`)
- `friend_requests`:
  - `id uuid primary key default gen_random_uuid()`
  - `requester_id uuid not null references public.profiles(id) on delete cascade`
  - `recipient_id uuid not null references public.profiles(id) on delete cascade`
  - `status text not null default 'pending' check (status in ('pending','accepted','rejected','canceled'))`
  - `note text check (char_length(note) <= 120)`
  - `created_at timestamptz not null default now()`, `updated_at timestamptz not null default now()`
  - Constraint: `check (requester_id <> recipient_id)`
  - Partial unique index: `unique (least(requester_id, recipient_id), greatest(requester_id, recipient_id)) where status = 'pending'`
- `friendships`:
  - Canonical undirected edge (`user_low uuid < user_high uuid`):
  - `user_low uuid not null references public.profiles(id) on delete cascade`
  - `user_high uuid not null references public.profiles(id) on delete cascade`
  - `primary key (user_low, user_high)`, `check (user_low < user_high)`
  - `created_at timestamptz not null default now()`
  - Indexes on both `(user_low)` and `(user_high)` for fast friend list queries.
- `blocks`: `(blocker_id uuid, blocked_id uuid, created_at timestamptz, primary key (blocker_id, blocked_id))`
- `reports`: `(id bigint generated always as identity primary key, reporter_id uuid, reported_user_id uuid, message_id uuid, reason text, details text, created_at timestamptz)`

### 2.5 Messaging (`conversations`, `conversation_members`, `messages`, `message_receipts`, `bot_delivery_jobs`)
- `conversations`:
  - `id uuid primary key default gen_random_uuid()`
  - `kind text not null default 'dm' check (kind in ('dm'))`
  - `dm_pair_key text unique` (`least(a,b) || ':' || greatest(a,b)` — guarantees at most one DM thread per pair)
  - `last_message_seq bigint not null default 0`
  - `updated_at timestamptz not null default now()`
- `conversation_members`:
  - `(conversation_id uuid references public.conversations(id) on delete cascade, user_id uuid references public.profiles(id) on delete cascade, muted_until timestamptz, allow_bot_speak boolean not null default true, primary key (conversation_id, user_id))`
- `messages`:
  - `server_seq bigint generated always as identity` (cursor pagination & deterministic ordering)
  - `id uuid primary key default gen_random_uuid()`
  - `conversation_id uuid not null references public.conversations(id) on delete cascade`
  - `sender_id uuid not null references public.profiles(id) on delete cascade`
  - `sender_device_id uuid not null`
  - `client_msg_id uuid not null`
  - `msg_type text not null check (msg_type in ('text','emoji','emotion_signal','bot_tts'))`
  - `reply_to_id uuid references public.messages(id) on delete set null`
  - `ciphertext bytea not null check (octet_length(ciphertext) <= 16384)` (16 KB cap prevents DB bloat)
  - `ratchet_header jsonb not null` (DH pubkey, `n`, `pn`, `ephemeral_pub` if X3DH init)
  - `deliver_to_bot boolean not null default false`
  - `created_at timestamptz not null default now()`
  - `expires_at timestamptz` (optional server relay TTL after all recipients ack, e.g. 30 days)
  - Unique: `unique (conversation_id, sender_id, client_msg_id)`
  - Composite cursor index: `create index messages_conv_seq_idx on public.messages (conversation_id, server_seq desc)`
- `message_receipts`:
  - `(message_id uuid references public.messages(id) on delete cascade, recipient_id uuid references public.profiles(id) on delete cascade, delivered_at timestamptz, read_at timestamptz, bot_played_at timestamptz, primary key (message_id, recipient_id))`
  - Constraint: server enforces monotonic transitions (`delivered_at` -> `read_at` / `bot_played_at`).
- `bot_delivery_jobs` (local SQLCipher primary; optional cloud status mirror via `message_receipts.bot_played_at`).

---

## 3. Row-Level Security (RLS) & Performance Rules

Per Supabase Postgres Best Practices:
1. **Wrap `auth.uid()` in scalar `SELECT`**: `(select auth.uid()) = user_id` so Postgres evaluates it once per statement, not per row.
2. **Private helper in `private` schema** (`SECURITY DEFINER`, `set search_path = ''`, `revoke execute ... from PUBLIC, anon, authenticated`):
   - `private.is_conversation_member(conv_id uuid)`
   - `private.is_blocked(u1 uuid, u2 uuid)`
3. **Never expose `profiles` directly to global `SELECT`**: Create an RPC `lookup_profile_by_aria_id(target_aria_id text)` (`SECURITY DEFINER`) that returns **only** `{id, aria_id, display_name, avatar_preset}` if `discoverable_by_id = true` AND neither user has blocked the other, rate-limited to prevent enumeration.
4. **Realtime Authorization**: Enable RLS on `realtime.messages` so users can subscribe **only** to `inbox:<auth.uid()>` and active `conv:<conversation_id>` where `private.is_conversation_member` is true.

---

## 4. Account Deletion Cascade

Edge Function `delete-account`:
1. Verifies fresh re-authentication (or recent JWT).
2. Calls `supabaseAdmin.auth.admin.deleteUser(uid)` -> `ON DELETE CASCADE` removes `profiles`, `devices`, `prekey_bundles`, `one_time_prekeys`, `friend_requests`, `friendships`, `blocks`, `conversation_members`, `message_receipts`.
3. Scrubs remaining messages sent by `uid` in shared DMs (or replaces with tombstone) and wipes local SQLCipher + `flutter_secure_storage` on client.
