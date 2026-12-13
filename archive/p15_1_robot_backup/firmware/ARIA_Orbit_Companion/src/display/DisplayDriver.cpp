#include "DisplayDriver.h"
#include <math.h>

namespace aria {

#if defined(ARIA_HW_PROFILE_GC9A01)
AriaLgfxDevice::AriaLgfxDevice() {
  {
    auto cfg = _bus.config();
    cfg.spi_host = SPI2_HOST;
    cfg.spi_mode = 0;
    cfg.freq_write = kBoard.spiWriteHz;
    cfg.freq_read = 16000000;
    cfg.spi_3wire = true;
    cfg.use_lock = true;
    cfg.dma_channel = SPI_DMA_CH_AUTO;
    cfg.pin_sclk = kBoard.tftSclk;
    cfg.pin_mosi = kBoard.tftMosi;
    cfg.pin_miso = kBoard.tftMiso;
    cfg.pin_dc = kBoard.tftDc;
    _bus.config(cfg);
    _panel.setBus(&_bus);
  }
  {
    auto cfg = _panel.config();
    cfg.pin_cs = kBoard.tftCs;
    cfg.pin_rst = kBoard.tftRst;
    cfg.pin_busy = -1;
    cfg.panel_width = 240;
    cfg.panel_height = 240;
    cfg.offset_x = 0;
    cfg.offset_y = 0;
    cfg.offset_rotation = 0;
    cfg.dummy_read_pixel = 8;
    cfg.dummy_read_bits = 1;
    cfg.readable = false;
    cfg.invert = true;       // Standard GC9A01 IPS inversion
    cfg.rgb_order = false;   // Verified during hardware color strip test
    cfg.dlen_16bit = false;
    cfg.bus_shared = false;
    _panel.config(cfg);
  }
  if (kBoard.tftBl >= 0) {
    auto cfg = _light.config();
    cfg.pin_bl = kBoard.tftBl;
    cfg.invert = false;
    cfg.freq = 44100;
    cfg.pwm_channel = 0;
    _light.config(cfg);
    _panel.setLight(&_light);
  }
  setPanel(&_panel);
}
#endif

bool DisplayDriver::begin() {
#if defined(ARIA_HW_PROFILE_GC9A01)
  if (!_tft.init()) return false;
  _tft.setRotation(0);
  _tft.setColorDepth(16);
  _tft.fillScreen(0x0000);

  _stripe.setColorDepth(16);
  _stripe.setPsram(false);
  _stripeReady = (_stripe.createSprite(240, kStripeRows) != nullptr);
  return _stripeReady;
#else
  Wire.begin(kBoard.oledSda, kBoard.oledScl);
  Wire.setClock(kBoard.i2cHz);
  bool ok = _oled.begin(SSD1306_SWITCHCAPVCC, kBoard.oledAddr);
  if (!ok) ok = _oled.begin(SSD1306_SWITCHCAPVCC, 0x3D);
  if (ok) {
    _oled.clearDisplay();
    _oled.display();
  }
  return ok;
#endif
}

void DisplayDriver::setBrightness(uint8_t pct) {
#if defined(ARIA_HW_PROFILE_GC9A01)
  if (kBoard.tftBl >= 0) {
    uint8_t v = static_cast<uint8_t>((constrain(pct, 5, 100) * 255) / 100);
    _tft.setBrightness(v);
  }
#else
  _oled.dim(pct < 40);
#endif
}

bool DisplayDriver::beginStripe(int16_t yStart, int16_t stripeHeight, uint16_t bg565) {
#if defined(ARIA_HW_PROFILE_GC9A01)
  if (!_stripeReady) return false;
  (void)yStart;
  (void)stripeHeight;
  _stripe.fillSprite(bg565);
  return true;
#else
  (void)yStart; (void)stripeHeight; (void)bg565;
  return false;
#endif
}

void DisplayDriver::clipToCircleStripe(int16_t yStart, int16_t stripeHeight, uint16_t bg565) {
#if defined(ARIA_HW_PROFILE_GC9A01)
  (void)bg565;
  for (int16_t row = 0; row < stripeHeight; ++row) {
    int16_t y = yStart + row;
    int16_t half = circleHalfSpan(y);
    int16_t left = 120 - half;
    int16_t right = 120 + half;
    if (left > 0) _stripe.drawFastHLine(0, row, left, 0x0000);
    if (right < 240) _stripe.drawFastHLine(right, row, 240 - right, 0x0000);
  }
#else
  (void)yStart; (void)stripeHeight; (void)bg565;
#endif
}

void DisplayDriver::endStripe(int16_t yStart, int16_t stripeHeight) {
#if defined(ARIA_HW_PROFILE_GC9A01)
  if (!_stripeReady) return;
  uint32_t t0 = micros();
  _tft.pushImage(0, yStart, 240, stripeHeight,
                 reinterpret_cast<const uint16_t*>(_stripe.getBuffer()));
  _lastTransferUs += (micros() - t0);
#else
  (void)yStart; (void)stripeHeight;
#endif
}

void DisplayDriver::runHardwareSelfTest() {
#if defined(ARIA_HW_PROFILE_GC9A01)
  // Color bar verification: Red, Green, Blue, White, Black + circular safe ring
  _tft.fillScreen(0x0000);
  _tft.fillRect(20, 60, 40, 60, 0xF800);  // Red
  _tft.fillRect(60, 60, 40, 60, 0x07E0);  // Green
  _tft.fillRect(100, 60, 40, 60, 0x001F); // Blue
  _tft.fillRect(140, 60, 40, 60, 0xFFFF); // White
  _tft.fillRect(180, 60, 40, 60, 0x4208); // Gray
  _tft.drawCircle(120, 120, 118, 0x675E);
  _tft.setTextDatum(MC_DATUM);
  _tft.setTextColor(0xFFFF, 0x0000);
  _tft.drawString("ARIA GC9A01 OK", 120, 150, 2);
#endif
}

void DisplayDriver::runTftDiagnostic(const char* mode) {
#if defined(ARIA_HW_PROFILE_GC9A01)
  if (!mode) return;
  if (strcasecmp(mode, "red") == 0) _tft.fillScreen(0xF800);
  else if (strcasecmp(mode, "green") == 0) _tft.fillScreen(0x07E0);
  else if (strcasecmp(mode, "blue") == 0) _tft.fillScreen(0x001F);
  else if (strcasecmp(mode, "white") == 0) _tft.fillScreen(0xFFFF);
  else if (strcasecmp(mode, "black") == 0) _tft.fillScreen(0x0000);
  else if (strcasecmp(mode, "eyes") == 0) {
    _tft.fillScreen(0x0000);
    _tft.drawCircle(120, 120, 116, 0x675E);
    _tft.fillCircle(82, 116, 24, 0x675E);
    _tft.fillCircle(158, 116, 24, 0x675E);
    _tft.fillCircle(82, 116, 10, 0x0000);
    _tft.fillCircle(158, 116, 10, 0x0000);
    _tft.fillCircle(87, 110, 4, 0xFFFF);
    _tft.fillCircle(163, 110, 4, 0xFFFF);
  } else if (strcasecmp(mode, "stripe") == 0) {
    for (int16_t y = 0; y < 240; y += kStripeRows) {
      if (beginStripe(y, kStripeRows, 0x0000)) {
        _stripe.fillRect(0, 0, 240, kStripeRows, (y / kStripeRows) % 2 == 0 ? 0x03EF : 0x001F);
        clipToCircleStripe(y, kStripeRows, 0x0000);
        endStripe(y, kStripeRows);
      }
    }
  } else {
    runHardwareSelfTest();
  }
#else
  (void)mode;
#endif
}

void DisplayDriver::setSpiWriteHz(uint32_t hz) {
#if defined(ARIA_HW_PROFILE_GC9A01)
  if (hz < 4000000UL) hz = 4000000UL;
  if (hz > 40000000UL) hz = 40000000UL;
  // LovyanGFX Bus_SPI freq_write can be tuned by reconfiguring bus
  auto* bus = static_cast<lgfx::Bus_SPI*>(_tft.getPanel()->getBus());
  if (bus) {
    auto cfg = bus->config();
    cfg.freq_write = hz;
    bus->config(cfg);
    _tft.init();
  }
#else
  (void)hz;
#endif
}

} // namespace aria
