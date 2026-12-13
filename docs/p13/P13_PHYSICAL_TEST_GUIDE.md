# ARIA P13 — Physical Hardware Verification Guide (`P13_PHYSICAL_TEST_GUIDE.md`)

## Flashing Instructions
1. Wire ESP32-C3 + 1.28" GC9A01 TFT per [`P13_HARDWARE_PINOUT.md`](file:///a:/app/docs/p13/P13_HARDWARE_PINOUT.md).
2. In Arduino IDE / `arduino-cli`, select **ESP32C3 Dev Module** with Partition Scheme **Minimal SPIFFS (1.9MB APP with OTA/190KB SPIFFS)** (`esp32:esp32:esp32c3:PartitionScheme=min_spiffs`).
3. Flash `A:\app\firmware\ARIA_Orbit_Companion\ARIA_Orbit_Companion.ino`.

## Physical Checklist
1. Open Serial Monitor (`115200` baud) -> confirm boot banner, type `selftest` -> verify Red/Green/Blue/White/Gray bars and circular ring.
2. Type `caps` -> verify `GC9A01_RGB565 (240x240) | Exprs=76 | Themes=10 | Seqs=13`.
3. Type `showcase` -> verify startup cinematic, neutral/happy/love/curious, Music, Battery, Circular Nav fixture, and Clock.
4. Open ARIA Android app -> Settings -> Bluetooth Companion -> Scan & connect `ARIA-Orbit`.
5. Confirm Hardware Capabilities card shows `GC9A01 240x240 • FW v3.0.0 • 76 expressions`.
6. Open **SENTIENT Studio** -> test themes, concepts, intensity, halo, brightness, and all 76 expressions.
7. Plug/unplug phone charger -> verify `Battery Dial` and charging badge update.
8. Play Spotify/YouTube Music -> verify circular vinyl Music Dashboard & marquee scrolling.
9. Start Google Maps navigation -> verify circular road map, speed, distance, and maneuver glyph, then stop navigation and verify Music/Face restoration.
10. Trigger AI conversation in ARIA -> verify `listening` -> `thinking` -> `searching` -> `talking` -> `idle`.
