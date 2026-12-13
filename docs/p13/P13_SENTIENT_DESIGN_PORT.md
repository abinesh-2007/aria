# ARIA P13 — SENTIENT Design Port (`P13_SENTIENT_DESIGN_PORT.md`)

**Authoritative Reference**: `A:\our ff\aria-sentient\renderer\`

1. **Primary Character**: `Pure Orbit` (`pure_orbit`) with twin optical carrier rings (`[77,119]` and `[163,119]`, radii `[28,31]`), detached short arc (`0.055..0.49` rad), independent iris/pupil tracking (`±9px` X, `±8px` Y), and upper-left catchlight reflection.
2. **All 8 Codex Concepts Ported**: `pure_orbit`, `living_orbit`, `celestial_orbit`, `liquid_intelligence`, `quantum_companion`, `dream_spirit`, `kinetic_halo`, `paper_lantern`.
3. **All 10 RGB565 Themes Ported**: `arctic_cyan` (default), `aurora_mint`, `cosmic_violet`, `solar_gold`, `ocean_blue`, `rose_quartz`, `crimson_energy`, `monochrome_white`, `adaptive_day_night`, `lantern_ember`.
4. **Embedded Optimizations**: Browser `CanvasRenderingContext2D` subpixel antialiasing and soft blur shadows are approximated via layered concentric RGB565 strokes (`mix565`), 22-step quantized polyline arcs, and a bounded 8-slot particle pool (`SentientRenderer.cpp`) with zero dynamic heap allocation in `loop()`.
