# ARIA Connect — Encryption Architecture

## 1. Critical Commercial Licensing Finding (Pub.dev Audit)

During Phase C0 `pub_dev_search` verification via `flutter_dart-mcp-server`, popular Signal packages on pub.dev carry **copyleft licenses incompatible with proprietary commercial distribution**:

| Package | Version | License | Commercial Verdict |
|---|---|---|---|
| `libsignal_protocol_dart` | `0.8.2` | **GPL-3.0** | **REJECT** (forces app source disclosure if distributed) |
| `libsignal` | `9.0.1` | **AGPL-3.0** | **REJECT** (network/copyleft obligations) |
| `supabase_chat_e2ee` | `0.1.0` | **GPL-3.0** | **REJECT** |
| `double_ratchet` | `0.2.1` | **MIT** | Permissive, but low adoption (`378` downloads) — needs full audit if used |
| `cryptography` / `cryptography_flutter` | `2.9.0` / `2.3.4` | **Apache-2.0** | **RECOMMENDED** (permissive, hardware-accelerated native AES/X25519/Ed25519) |
| `flutter_secure_storage` | `11.2.0` | **BSD-3-Clause** | **RECOMMENDED** (Android Keystore-backed EncryptedSharedPreferences/KeyStore) |
| `sqflite_sqlcipher` | `3.4.1` | **MIT** | **RECOMMENDED** (SQLCipher AES-256 page encryption at rest) |

**Decision**: Implement the standardized **X3DH + Double Ratchet** protocol directly in `lib/core/connect/crypto/` atop `cryptography` + `cryptography_flutter` (Apache-2.0) — ~450 lines of pure, auditable Dart verified against Signal's published X3DH/Double Ratchet test vectors, with zero copyleft risk.

---

## 2. Cryptographic Primitives

| Purpose | Algorithm | Library |
|---|---|---|
| Identity Signing Key (`IK_sig`) | **Ed25519** | `cryptography` (`Ed25519`) |
| Identity / Ephemeral / Ratchet DH | **X25519** | `cryptography` (`X25519`) |
| Key Derivation (X3DH & Root/Chain KDF) | **HKDF-SHA256** | `cryptography` (`Hkdf(hmac: Hmac.sha256())`) |
| Message AEAD | **ChaCha20-Poly1305** (or **AES-256-GCM**) | `cryptography` (`Chacha20.poly1305Aead()`) |
| Local DB Encryption | **SQLCipher (AES-256-CBC + HMAC-SHA512)** | `sqflite_sqlcipher` |
| Master Key Storage | **Android Keystore (StrongBox/TEE)** | `flutter_secure_storage` |

---

## 3. Session Establishment (X3DH) & Forward Secrecy (Double Ratchet)

1. **Registration**:
   - Device generates `IK_dh` (X25519), `IK_sig` (Ed25519), Signed PreKey `SPK` (X25519, signed by `IK_sig`), and batch of 50 One-Time PreKeys `OPK_1..50` (X25519).
   - Private keys stay in `flutter_secure_storage` / SQLCipher; public keys upload to `prekey_bundles` & `one_time_prekeys`.
2. **Session Init (Sender -> Recipient)**:
   - Sender calls `claim_prekey_bundle(recipient_uid)` -> receives `IK_dh_B`, `SPK_B`, signature, and 1 `OPK_B` (atomically marked claimed).
   - Verifies `Ed25519.verify(SPK_B, sig, IK_sig_B)`.
   - Computes `DH1 = X25519(IK_dh_A, SPK_B)`, `DH2 = X25519(EK_A, IK_dh_B)`, `DH3 = X25519(EK_A, SPK_B)`, `DH4 = X25519(EK_A, OPK_B)`.
   - Derives `SK = HKDF-SHA256(DH1 || DH2 || DH3 || DH4, info: "ARIA_CONNECT_X3DH_V1")`.
3. **Double Ratchet Per-Message**:
   - Root ratchet advances on every DH ping-pong (`DH(our_ratchet, their_ratchet)`).
   - Symmetric chain ratchet advances per message (`HMAC-SHA256`), yielding a unique 32-byte `message_key` + 12-byte nonce.
   - Out-of-order messages supported via bounded skipped-message key cache (`MAX_SKIP = 100`, TTL 7 days).
4. **Safety Number / QR Verification**:
   - `SafetyFingerprint = SHA-256(sort(IK_sig_A, IK_sig_B))` formatted as 12×5-digit blocks + encoded in friend QR code so couples/family can verify zero MITM.

---

## 4. Key Rotation, Backup & Bot Security Boundary

- **SPK Rotation**: Client rotates `SPK` every 7 days; replenishes `OPK` batch when remaining unclaimed count drops below `15`.
- **Bot Boundary**: ESP32-C3 has **no** E2EE keys and **never** receives message text or cryptographic secrets. Decryption happens strictly inside the authenticated recipient phone's memory; only synthesized audio (phone/BT speaker) and OLED expression commands (`F|<expr>`, `A|<amp>`) cross to the hardware layer.
- **No Unencrypted Cloud Backup**: `AndroidManifest.xml` should explicitly set `android:allowBackup="false"` (or exclude `sqflite` / `flutter_secure_storage` via `fullBackupContent` / `dataExtractionRules`) so plaintext chat history is never uploaded unencrypted to Google Drive Backup.
