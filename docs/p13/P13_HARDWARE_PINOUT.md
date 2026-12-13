# ARIA P13 — Hardware Pinout & Board Profiles (`P13_HARDWARE_PINOUT.md`)

All hardware configuration is centralized in [`src/config/BoardConfig.h`](file:///a:/app/firmware/ARIA_Orbit_Companion/src/config/BoardConfig.h).

## 1. New Profile: `ARIA_HW_PROFILE_GC9A01` (Default)

### 1.28" 240×240 Circular SPI TFT (GC9A01)
| TFT Pin | ESP32-C3 GPIO | Notes |
|---|---|---|
| VCC | 3.3V (regulated) | Do not power from 5V |
| GND | GND | Common ground |
| CS | GPIO 3 | Safe general-purpose GPIO |
| RESET | GPIO 21 | Safe on USB-CDC (`CDCOnBoot`); reassign or tie to EN if using UART0 TX debug |
| DC / A0 | GPIO 7 | Safe GPIO |
| MOSI / SDA | GPIO 6 | SPI2 MOSI |
| SCK | GPIO 4 | SPI2 SCLK (40 MHz write) |
| LED / BL | 3.3V / `-1` | Optional PWM backlight pin configurable in `kBoard.tftBl` |

### Reserved I2S0 Audio Pins (Single ESP32-C3 I2S Peripheral)
> **Important**: ESP32-C3 has **one** I2S0 peripheral (`BCLK` & `LRCLK` shared). Audio is **not** initialized in P13 unless explicitly enabled for Voice Integration.

| Module | Pin | ESP32-C3 GPIO | Notes |
|---|---|---|---|
| INMP441 Mic | VDD / GND / L-R | 3.3V / GND / GND | Left channel |
| INMP441 Mic | SCK / WS / SD | GPIO 0 / GPIO 1 / GPIO 5 | Shared I2S0 clocks |
| MAX98357A Amp | BCLK / LRCLK / DIN | GPIO 0 / GPIO 1 / GPIO 10 | 8Ω 0.5W speaker across SPK+/SPK− only |

**Boot-Strapping Safety**: Avoids ESP32-C3 strapping pins **GPIO 2, GPIO 8, GPIO 9** and USB **GPIO 18, GPIO 19**.

## 2. Legacy Profile: `ARIA_HW_PROFILE_SSD1306`

Define `#define ARIA_HW_PROFILE_SSD1306` in `BoardConfig.h` (or build flag `-DARIA_HW_PROFILE_SSD1306`) to target the 128×64 I2C OLED (`SDA=GPIO4`, `SCL=GPIO5`, `0x3C`/`0x3D`). Original V2 OLED firmware is also preserved at [`ARIA_Orbit_Companion_V2_OLED.ino`](file:///a:/app/firmware/ARIA_Orbit_Companion_V2_OLED/ARIA_Orbit_Companion_V2_OLED.ino).
