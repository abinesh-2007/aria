# ARIA P13 — BLE Protocol V3 (`P13_BLE_PROTOCOL_V3.md`)

Preserves `ARIA-Orbit` device name and GATT service `b3a10001-7c9b-4a28-9f6b-55e5f8020001` (`b3a10002` text, `b3a10003` binary/nav, `b3a10004` cap/ACK notify).

## 1. Text Control Commands (`b3a10002`, `\n`-terminated)
- **V1/V2 Preserved**: `B|<pct>|<0|1>`, `M|<P|A|S>|<pos>|<dur>|<title>|<artist>`, `V|<A|F|M|C|N|K|B>`, `F|<expr>`, `A|<0..100>`
- **V3 Extended**: `E|<expr>|<intensity_10_125>`, `T|<theme_id>`, `C|<concept_id>`, `S|<seq_id>`, `Y|<activity_id>`, `G|<gx>|<gy>`, `H|<halo_0_100>`, `L|<bright_5_100>`, `R|<0|1>`, `K|<epochSec>|<tzOffsetMin>`, `D|<showcase|stop>`

## 2. Binary & Capability Responses (`b3a10003` / `b3a10004`)
- `0x81 RESP_CAP` (16 bytes in V3; 7-byte V2 prefix preserved): `[0]=0x81, [1]=3, [2]=width, [3]=height, [4]=flags, [5..6]=1024 LE, [7]=displayType(1=GC9A01), [8]=76, [9]=10, [10]=8, [11]=13, [12]=audioCapFlags, [13..15]=3.0.0`.
- `0x10 PKT_NAV_VECTOR`: Compact screen-relative road & route polylines for 240×240 local rendering (`1–2` BLE packets instead of `115,200` bytes).
- Legacy `0x01`/`0x02`/`0x03` 1,024-byte V2 frames remain supported and upscale cleanly on TFT.
