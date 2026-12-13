# ARIA Orbit P12 — Shared BLE MiniMap Protocol (Version 2)

## 1. GATT Service & Characteristics
All features share a **single BLE connection** to peripheral `ARIA-Orbit`:

| Role | UUID | Properties | Purpose |
| :--- | :--- | :--- | :--- |
| Service | `b3a10001-7c9b-4a28-9f6b-55e5f8020001` | Primary | ARIA Companion GATT Service |
| Text Control (V1+) | `b3a10002-7c9b-4a28-9f6b-55e5f8020001` | Write / Write NR | `B\|`, `M\|`, `F\|`, `V\|`, `A\|` commands |
| Map Frame Binary (V2) | `b3a10003-7c9b-4a28-9f6b-55e5f8020001` | Write / Write NR | Binary MiniMap frame & control packets |
| Capability & ACK (V2) | `b3a10004-7c9b-4a28-9f6b-55e5f8020001` | Read / Notify + `0x2902` | Firmware capability & frame ACK/NACK |

- Older V1 firmware exposes only `b3a10002`. Android detects the absence of `b3a10003` and marks `compatibility = outdated_firmware` without affecting battery, music, or expressions.
- Android requests `MTU = 185` (`maxAttPayload = min(mtu - 3, 180)`) and falls back to `20` bytes if MTU negotiation is unavailable.

## 2. Framebuffer Specification (128 × 64 Monochrome OLED)
- **Total Size**: Exactly `1,024` bytes (`128 * 64 / 8`).
- **Layout**: Native SSD1306 **page-major**, **column-order**:
  - `8` vertical pages (`page = y / 8`, `0..7`), `128` columns (`x = 0..127`).
  - `byteIndex = page * 128 + x`.
- **Bit Order**: **LSB = top pixel** of each 8-pixel vertical column (`bit = y % 8`, mask `1 << (y & 7)`).
- **Pixel Polarity**: `1` = illuminated monochrome blue pixel, `0` = black background.

## 3. Binary Map Packet Framing (`b3a10003`)
Every GATT write is serialized with response (`WRITE_TYPE_DEFAULT`) across the single connection:

1. **`0x05` `PKT_CAP_REQ`** (2 bytes): `[0x05, protoVer(2)]`
2. **`0x01` `PKT_FRAME_START`** (12 bytes):
   - `[0]`: `0x01`
   - `[1]`: `protoVer` (`2`)
   - `[2..3]`: `frameId` (`uint16` LE)
   - `[4..5]`: `totalBytes` (`uint16` LE = `1024`)
   - `[6]`: `totalChunks` (`uint8`, `1..64`)
   - `[7]`: `flags` (`bit0 = navActive`, `bit1 = offRoute`, `bit2 = gpsLost`)
   - `[8..11]`: `crc32` (`uint32` LE, IEEE 802.3 CRC-32 of the 1,024-byte framebuffer)
3. **`0x02` `PKT_FRAME_CHUNK`** (`4 + chunkLen` bytes, `chunkLen <= maxAttPayload - 4`):
   - `[0]`: `0x02`
   - `[1]`: `chunkIndex` (`uint8`, sequential `0..totalChunks-1`)
   - `[2..3]`: `frameId` (`uint16` LE)
   - `[4..]`: raw SSD1306 framebuffer slice
4. **`0x03` `PKT_FRAME_COMMIT`** (7 bytes):
   - `[0]`: `0x03`
   - `[1..2]`: `frameId` (`uint16` LE)
   - `[3..6]`: `crc32` (`uint32` LE)
5. **`0x04` `PKT_NAV_STOP`** (3 bytes):
   - `[0]`: `0x04`, `[1..2]`: `frameId` (`uint16` LE) — clears OLED navigation immediately.

## 4. Firmware Responses (`b3a10004`)
1. **`0x81` `RESP_CAP`** (7 bytes):
   `[0]=0x81, [1]=protoVer(2), [2]=128, [3]=64, [4]=0x03 (doubleBuffer|crc32), [5..6]=1024 LE`
2. **`0x82` `RESP_ACK`** (4 bytes):
   `[0]=0x82, [1..2]=frameId LE, [3]=status`
   - `0`: `ACK_OK` (frame atomically committed to active buffer)
   - `1`: `ACK_CRC_ERR`
   - `2`: `ACK_INCOMPLETE`
   - `3`: `ACK_FRAME_MISMATCH`
   - `4`: `ACK_LEN_ERR`
   - `5`: `ACK_TIMEOUT` (partial transfer discarded after `2,500 ms`)

## 5. Display Priority & Expiry (`V|A` Auto Mode)
1. **Priority 1**: Active valid navigation (`lastValidNavMs` age `<= 12,000 ms` and BLE connected).
2. **Priority 2**: Active music playback (`M|P` or `M|A`).
3. **Priority 3**: Original Orbit V1 expressions (`F|<expr>` or `NEUTRAL`).

Battery (`B|...`) and Music (`M|...`) packets never extend `lastValidNavMs`.
