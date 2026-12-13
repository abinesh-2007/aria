# P14 Hardware Audio Pinout (`P14_HARDWARE_AUDIO_PINOUT.md`)

## 1. ESP32-C3 Pin Allocation (`BoardConfig.h`)

| Subsystem | Signal | ESP32-C3 GPIO | Notes |
| :--- | :--- | :--- | :--- |
| **GC9A01 TFT (SPI)** | CS | GPIO 3 | Existing P13 |
| | RESET | GPIO 21 | Existing P13 (U0TXD unused when native USB CDC enabled) |
| | DC / A0 | GPIO 7 | Existing P13 |
| | MOSI / SDA | GPIO 6 | Existing P13 |
| | SCLK | GPIO 4 | Existing P13 |
| | BL | External 3.3V | Module backlight |
| **INMP441 I2S Mic** | SCK / BCLK | GPIO 0 | Shared I2S0 bit clock |
| | WS / LRCLK | GPIO 1 | Shared I2S0 word select |
| | SD (Data In) | GPIO 5 | 24-bit left-justified in 32-bit slot |
| | L/R | GND | Left channel selected |
| | VDD | 3.3V | Regulated 3.3V |
| **MAX98357A I2S Amp** | BCLK | GPIO 0 | Shared I2S0 bit clock |
| | LRCLK | GPIO 1 | Shared I2S0 word select |
| | DIN (Data Out) | GPIO 10 | 16-bit mono PCM |
| | GAIN | Module default | Check module jumper before raising software ceiling |
| | SD | Module enable | Tied or pulled high per module |
| | SPK+ / SPK- | Direct to 8-ohm 0.5W speaker | **Never connect SPK- or SPK+ to GND** |

## 2. Conflict & Boot-Strapping Verification
- USB CDC (`GPIO 18`, `GPIO 19`) untouched.
- Strapping pins (`GPIO 2`, `GPIO 8`, `GPIO 9`) untouched.
- Note: `GPIO 0` is safe for I2S clock output after boot; `I2sAudioEngine` only installs `I2S_NUM_0` when explicitly starting mic capture or speaker playback.
