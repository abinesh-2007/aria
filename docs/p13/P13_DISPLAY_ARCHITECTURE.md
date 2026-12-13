# ARIA P13 — Display Rendering Architecture (`P13_DISPLAY_ARCHITECTURE.md`)

## 1. Graphics Library Selection: `LovyanGFX 1.3.1`

| Criterion | `LovyanGFX 1.3.1` (Selected) | `TFT_eSPI` | `Adafruit_GC9A01A` |
|---|---|---|---|
| Pin Config | Pure C++ runtime `Bus_SPI` + `Panel_GC9A01` in `DisplayDriver.cpp` | Requires editing library `User_Setup.h` | Pure C++ constructor |
| ESP32-C3 SPI DMA | Built-in `SPI_DMA_CH_AUTO` on `SPI2_HOST` | Partial | No DMA sprite push |
| Stripe Sprite Support | Native `LGFX_Sprite` (`240x12` = 5,760B) | `TFT_eSprite` | Canvas16 only |

## 2. Stripe-Buffer Memory Strategy

A full 240×240 RGB565 framebuffer costs `115,200` bytes (`230,400` bytes double-buffered), which exceeds safe BLE + stack headroom on ESP32-C3. Instead, [`DisplayDriver`](file:///a:/app/firmware/ARIA_Orbit_Companion/src/display/DisplayDriver.cpp) allocates a single **12-row `LGFX_Sprite`** (`240 × 12 × 2 = 5,760` bytes) and renders 20 horizontal stripes top-to-bottom (`y0 = 0..228`) with circular chord clipping (`120 - sqrt(14400 - (y+0.5-120)^2)`).
