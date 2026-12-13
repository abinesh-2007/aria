# ARIA Connect — Free-Tier Capacity Analysis

## 1. Verified Platform Quotas

| Platform | Quota / Limit | Verified Source |
|---|---|---|
| **Supabase Free** — Database | **500 MB** storage | `supabase_mcp` `search_docs` |
| **Supabase Free** — Egress | **5 GB / month** | `supabase_mcp` `search_docs` |
| **Supabase Free** — Auth | **50,000 MAU / month** | `supabase_mcp` `search_docs` |
| **Supabase Free** — Built-in SMTP | **2 emails / hour** (team members only!) | `supabase_mcp` `search_docs` |
| **Supabase Free** — Realtime Peak Connections | **200 concurrent WebSocket connections** | `supabase_mcp` `search_docs` |
| **Supabase Free** — Realtime Messages | **2,000,000 messages / month** | `supabase_mcp` `search_docs` |
| **Supabase Free** — Edge Functions | **500,000 invocations / month**, 150s wall-clock, 2s CPU | `supabase_mcp` `search_docs` |
| **Supabase Free** — Inactivity & Backups | **Pauses after 7 days inactivity**, no daily backups | `supabase_mcp` `search_docs` |
| **Firebase Spark (Free)** — FCM | **$0**, **unlimited** total message volume; **600,000 msgs/min** HTTP v1 token bucket | `search_web` Google FCM docs |

---

## 2. Hard Launch Blockers on Unmodified Free Tier

1. **Built-in SMTP (`2 emails/hr`, team-only)**: **BLOCKER** for email signup/OTP.
   - **Mitigation**: Use **Google Sign-In** (`signInWithIdToken` via `google_sign_in`) as primary one-tap auth + configure **Custom SMTP** (e.g., Resend free tier `3,000 emails/mo` or Brevo `300 emails/day`) before public beta.
2. **7-Day Inactivity Pause**: Acceptable during C1–C5 development; **unacceptable** for paying customers.
3. **200 Concurrent Realtime Connections**: Easily exhausted if backgrounded phones stay connected.
   - **Mitigation**: **Disconnect Realtime WebSocket on `AppLifecycleState.paused`/`detached`**; subscribe only to 1 multiplexed channel (`inbox:<uid>`) in foreground; rely on **FCM Spark (unlimited free)** for background wakeups.

---

## 3. Quantitative Capacity Modeling

Assume typical active friend/couple usage: **20 messages/user/day** (~350 bytes envelope + ~120 bytes receipt):
- **DB Storage (500 MB)**:
  - Each encrypted row + indexes ≈ **1.2 KB**.
  - 500 MB holds ~**416,000 messages** (~300 MB usable data + ~200 MB indexes/WAL overhead).
  - With **30-day server TTL** on acknowledged messages (client keeps permanent local history in SQLCipher), **1,000 active users** sending 20 msgs/day = `600,000` msgs/mo -> only **~360,000–400,000 rows** steady-state if pruned weekly, fitting right near the 500 MB ceiling.
- **Realtime Messages (2M / month)**:
  - Using **Private Broadcast** (`realtime.broadcast_changes` on `inbox:<recipient_uid>`): 1 send + 1 receive = **2 Realtime messages** per live foreground delivery (plus optional typing/emotional burst).
  - 2,000,000 msgs/mo ÷ 30 days ≈ **66,666 msgs/day**.
  - At 30% foreground delivery (70% via FCM wakeup + REST fetch), 66k Realtime msgs/day supports **~5,500 DAU** if receipts batch and typing indicators are throttled (`<= 1 event / 3s`).
- **Peak Concurrent Connections (200)**:
  - With foreground-only WebSockets (average session ~15 min/day = ~1% duty cycle), **200 concurrent connections** ≈ **15,000–20,000 DAU** *outside* simultaneous evening peaks, or **~1,500–2,000 DAU** assuming 10% peak concurrency.
- **Edge Functions (500,000 / month)**:
  - Trigger `dispatch-push` **only** when recipient has no active Realtime Presence / foreground heartbeat -> ~70% of messages -> `500k` invocations supports **~714k messages/month** (~1,200 DAU at 20 msgs/day).

---

## 4. Commercial Upgrade Triggers (Free -> Supabase Pro `$25/mo`)

Upgrade to **Supabase Pro (`$25/mo`: 8 GB DB, 250 GB egress, 500 concurrent Realtime, 5M Realtime msgs, 2M Edge Functions, no inactivity pause, daily backups)** as soon as **any** metric hits:
- **> 120 peak concurrent Realtime connections** (60% of 200)
- **> 300 MB DB size** (60% of 500 MB)
- **> 300,000 Edge Function calls/month**
- **First paying/external beta customer cohort** (to eliminate 7-day pause & enable daily backups).
