# P14 VoiceLink Hybrid BLE + Wi-Fi Protocol (`P14_VOICELINK_PROTOCOL.md`)

## 1. Control Plane (BLE V3 GATT `b3a10002` / `b3a10004`)
Retains all V1/V2/V3 commands (`B|`, `M|`, `F|`, `V|`, `A|`, `E|`, `T|`, `C|`, `S|`, `Y|`, `G|`, `H|`, `L|`, `R|`, `K|`, `D|`) and adds:
- `VL|KEY|<64-hex>\n`: Provisions the 256-bit shared VoiceLink key over BLE.
- `VL|WIFI|<ssid>|<pass>\n`: Provisions 2.4 GHz Wi-Fi / hotspot credentials to NVS.
- `VL|NET|AP\n` / `VL|NET|OFF\n` / `VL|NET|STATUS\n`: Starts `ARIA-Orbit-Audio` SoftAP, turns Wi-Fi off, or requests status.
- `VL|MIC|START|<sid>\n` / `VL|MIC|STOP|<sid>\n`: Starts/stops robot mic capture.
- `VL|SPK|START|<sid>\n` / `VL|SPK|STOP|<sid>\n`: Starts/stops robot speaker playback.
- `VL|CANCEL|<sid>\n`: Immediate cancel of active audio session.
- `VL|VOL|<0..100>\n`, `VL|MUTE|MIC|<0|1>\n`, `VL|MUTE|SPK|<0|1>\n`, `VL|TEST|MIC\n`, `VL|TEST|SPK\n`.
- Notification `0x83 RESP_VOICELINK_STATUS` (12 bytes on `b3a10004`): `[0]=0x83, [1]=netState, [2]=flags, [3]=volumePct, [4..7]=IPv4, [8..9]=port(8765 LE), [10..11]=micRmsMilli(LE)`.

## 2. Data Plane (Authenticated AES-256-CTR TCP on Port `8765`)
### Handshake
1. Server -> Client: `"VL01" + 0x01 + 16B serverNonce` (21 B)
2. Client -> Server: `"VL01" + 0x02 + 32B HMAC-SHA256(key, serverNonce) + 16B clientNonce` (53 B)
3. Server -> Client: `"VL01" + 0x03 + 1B capFlags` (6 B)
4. Session keys: `sessionAesKey = SHA256(key || serverNonce || clientNonce)`, `C2S_IV = SHA256("C2S"||sNonce||cNonce)[0..15]`, `S2C_IV = SHA256("S2C"||sNonce||cNonce)[0..15]`.

### Encrypted Packet Framing
`['V','L', 0x01, type, sessionId(4B LE), seq(4B LE), payloadLen(2B LE <= 1280), payload, crc32(4B LE)]`
- `0x11 MIC_PCM`: 640 B (20 ms 16 kHz mono s16le)
- `0x12 SPK_PCM`: <= 1280 B (16 kHz mono s16le)
- `0x13 SPK_END`: 0 B end-of-utterance marker
- `0x14 SPK_ACK_START` / `0x15 SPK_ACK_DONE`: Physical speaker start/drain acknowledgements
- `0x16 CANCEL`: Immediate session abort
- `0x17 PING` / `0x18 PONG`: RTT latency measurement
