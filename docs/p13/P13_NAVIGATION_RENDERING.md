# ARIA P13 — Circular Navigation Rendering (`P13_NAVIGATION_RENDERING.md`)

Implemented in [`CircularNavRenderer.cpp`](file:///a:/app/firmware/ARIA_Orbit_Companion/src/navigation/CircularNavRenderer.cpp) and [`NavigationFrameEncoder.kt`](file:///a:/app/android/app/src/main/kotlin/com/aicompanion/app/ai_companion/navigation/NavigationFrameEncoder.kt):

- **Bandwidth Constraint**: Uncompressed 240×240 RGB565 = `115,200` bytes (~640 BLE packets). BLE V3 uses `0x10 PKT_NAV_VECTOR` to transmit quantized ego-centered surrounding OSM road polylines (`[-120, 120]`), optional authentic route polyline (`routeAvailable` flag), maneuver icon code, distance, speed (`km/h` or `--`), and GPS/rerouting state in `~40–320` bytes.
- **No Fabricated Routes**: In Google Maps Companion mode when route geometry is unavailable (`routeAvailable == false`), `CircularNavRenderer` renders authentic OSM roads + `"Roads only"` pill and never draws a fake route polyline.
- **5 Navigation Palettes**: `dark`, `contrast`, `cockpit`, `day`, `night`.
- **Stale Expiry**: Cleared automatically after `12,000 ms` (`kStaleNavMs`) or BLE disconnect.
