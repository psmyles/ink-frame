// The E1003's panel: 10.3" ED103TC2, 16 greys, through the IT8951 (it8951.h). A refresh
// takes a few seconds: the frame is built in a PSRAM buffer (one grey level per pixel),
// then sent whole.
#include <Fonts/FreeSans24pt7b.h>
#include <Wire.h>
#include <esp_heap_caps.h>

#include "board/board.h"
#include "board/spi_bus.h"
#include "display/display.h"
#include "display/panel.h"
#include "display/png_frame.h"
#include "fonts/FreeSansBold36pt7b.h"
#include "fonts/FreeSansBold48pt7b.h"
#include "it8951.h"
#include "util/log.h"

namespace display {

static const uint8_t kBlack = 0, kWhite = 15;
// Seeed's VCOM for the E1003's panel.
static const uint16_t kVcomMv = 1400;
// A clearing refresh (INIT) before the first picture after power-on and then every this
// many, against ghosting.
static const uint16_t kClearEvery = 20;
RTC_DATA_ATTR static uint16_t s_sinceClear = 0;

// How bright each grey looks on the panel (the gray16 `color`s in shared/presets.json,
// measured), and halfway between black and white: the battery number goes white below that.
static const uint8_t kBrightness[16] = {44, 50, 55, 59, 66, 70, 79, 85, 87, 95, 102, 111, 115, 122, 127, 133};
static const uint8_t kDarkBelow = 88;

// One grey level (0–15) per pixel, as a GFX canvas for text and shapes.
class GrayCanvas : public Adafruit_GFX {
 public:
  GrayCanvas() : Adafruit_GFX(SCREEN_WIDTH, SCREEN_HEIGHT) {}
  uint8_t* buffer = nullptr;
  void drawPixel(int16_t x, int16_t y, uint16_t c) override {
    if (buffer && x >= 0 && y >= 0 && x < _width && y < _height) buffer[y * _width + x] = c;
  }
  void fillScreen(uint16_t c) override {
    if (buffer) memset(buffer, c, _width * _height);
  }
  void drawFastHLine(int16_t x, int16_t y, int16_t w, uint16_t c) override {
    if (!buffer || y < 0 || y >= _height) return;
    if (x < 0) w += x, x = 0;
    if (x + w > _width) w = _width - x;
    if (w > 0) memset(buffer + y * _width + x, c, w);
  }
};

static GrayCanvas s_canvas;
static bool s_ready = false, s_ok = false;

static bool frame() {
  if (!s_canvas.buffer) {
    s_canvas.buffer = static_cast<uint8_t*>(heap_caps_malloc(SCREEN_WIDTH * SCREEN_HEIGHT, MALLOC_CAP_SPIRAM));
  }
  if (!s_canvas.buffer) LOGLN("display: no PSRAM for the frame buffer");
  return s_canvas.buffer != nullptr;
}

static void begin() {
  if (s_ready) return;
  s_ready = true;
  s_ok = it8951::begin(spiBus(), kVcomMv);
}

// The room's temperature from the SHT40 (°C), for the controller's waveform; 20 if it
// doesn't answer.
static uint8_t crc8(const uint8_t* d, int n) {
  uint8_t c = 0xFF;
  for (int i = 0; i < n; i++) {
    c ^= d[i];
    for (int b = 0; b < 8; b++) c = c & 0x80 ? (c << 1) ^ 0x31 : c << 1;
  }
  return c;
}

static int temperature() {
  int t = 20;
  Wire.begin(I2C_SDA_PIN, I2C_SCL_PIN);
  Wire.beginTransmission(SHT40_ADDRESS);
  Wire.write(0xFD);  // measure, high precision
  if (Wire.endTransmission() == 0) {
    delay(10);
    uint8_t d[6];
    if (Wire.requestFrom(SHT40_ADDRESS, 6) == 6) {
      for (uint8_t& b : d) b = Wire.read();
      if (crc8(d, 2) == d[2]) t = static_cast<int>(lroundf(-45 + 175 * ((d[0] << 8) | d[1]) / 65535.0f));
    }
  }
  Wire.end();
  return constrain(t, 0, 50);
}

// The canvas onto the panel.
static void toPanel() {
  begin();
  if (!s_ok) return;
  const int t = temperature();
  if (!it8951::load(s_canvas.buffer, SCREEN_WIDTH, SCREEN_HEIGHT)) return;
  if (s_sinceClear == 0 || s_sinceClear >= kClearEvery) {
    it8951::refresh(it8951::Mode::init, t);
    s_sinceClear = 0;
  }
  it8951::refresh(it8951::Mode::gc16, t);
  s_sinceClear++;
}

const Style& style() {
  // Its pixels are ~1.8× finer than the E1002's: the layout at twice the size, centred.
  static const Style s{SCREEN_WIDTH,          SCREEN_HEIGHT,         2,
                       (SCREEN_HEIGHT - 960) / 2, &FreeSansBold36pt7b, &FreeSansBold48pt7b,
                       &FreeSans24pt7b,       kBlack,                kWhite};
  return s;
}

void present(const std::function<void(Adafruit_GFX&)>& draw) {
  if (!frame()) return;
  draw(s_canvas);
  toPanel();
}

// ── Photos ──────────────────────────────────────────────────────────────────────

// The app's PNGs use the levels' device colours (0x00, 0x11, … 0xFF); anything else is
// drawn as the nearest grey to its brightness.
static uint8_t level(uint8_t r, uint8_t g, uint8_t b) {
  const int luma = (r * 77 + g * 150 + b * 29) >> 8;
  return static_cast<uint8_t>((luma + 8) / 17);
}

bool decodePhoto(const char* path) {
  if (!frame()) return false;
  memset(s_canvas.buffer, kWhite, SCREEN_WIDTH * SCREEN_HEIGHT);
  return decodePng(path, s_canvas.buffer, SCREEN_WIDTH, SCREEN_HEIGHT, level);
}

// The battery as on the E1002, at the same size on the panel: the classic GFX font at
// twice its size (digits 10 × 14 pixels, about 1.6 mm tall), and a 2-pixel bar.
static const int kScale = 2, kGlyphH = 7 * kScale, kAdvance = 6 * kScale, kInset = 4 * kScale;
static const int kNumberX = kInset, kNumberY = SCREEN_HEIGHT - kInset - kGlyphH;
static const int kBarH = 2;
// The failed-check mark, without red: a dot after the number in its colour, or a thicker
// piece at the bar's left end.
static const int kDot = 5 * kScale, kDotGap = 2 * kScale;
static const int kStubW = 48, kStubH = 8;

void showPhoto(int batteryPct, overlay::Battery battery, bool checkFailed) {
  photoShown();
  if (!s_canvas.buffer) return;
  GrayCanvas& g = s_canvas;
  const bool asNumber = battery == overlay::Battery::number;
  char number[8] = "";
  if (asNumber && batteryPct >= 0) snprintf(number, sizeof number, "%d%%", batteryPct);
  const int numberW = number[0] ? static_cast<int>(strlen(number)) * kAdvance - kScale : 0;
  if (!asNumber) {
    if (batteryPct >= 0) {
      const int left = overlay::barLength(SCREEN_WIDTH, batteryPct);
      g.fillRect(0, SCREEN_HEIGHT - kBarH, left, kBarH, kBlack);
      g.fillRect(left, SCREEN_HEIGHT - kBarH, SCREEN_WIDTH - left, kBarH, kWhite);
    }
    if (checkFailed) g.fillRect(0, SCREEN_HEIGHT - kStubH, kStubW, kStubH, kBlack);
  } else {
    // White digits over a dark part of the photo, black over a light one.
    const bool white = number[0] && overlay::darkUnder(g.buffer, SCREEN_WIDTH, SCREEN_HEIGHT, kNumberX - kScale,
                                                       kNumberY - kScale, numberW + 2 * kScale, kGlyphH + 2 * kScale,
                                                       kBrightness, sizeof kBrightness, kDarkBelow);
    const uint16_t colour = white ? kWhite : kBlack;
    if (number[0]) {
      g.setFont(nullptr);
      g.setTextSize(kScale);
      g.setTextColor(colour);  // no background: the photo shows between
      g.setCursor(kNumberX, kNumberY);
      g.print(number);
    }
    if (checkFailed) {
      g.fillRect(number[0] ? kNumberX + numberW + kDotGap : kNumberX, kNumberY + kScale, kDot, kDot, colour);
    }
  }
  toPanel();
  LOGF("display: photo shown (battery %s)\n", asNumber ? "number" : "bar");
}

void sleep() {
  if (s_ready && s_ok) it8951::sleep();
  s_ready = s_ok = false;
}

}  // namespace display
