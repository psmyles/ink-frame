// The E1002's panel: 7.3" E Ink Spectra 6 through GxEPD2. A full refresh takes ~20 s,
// so the same screen is never drawn twice in a row (screens.cpp).
#include <Fonts/FreeSans12pt7b.h>
#include <Fonts/FreeSansBold18pt7b.h>
#include <Fonts/FreeSansBold24pt7b.h>
#include <GxEPD2_7C.h>
#include <esp_heap_caps.h>

#include "board/board.h"
#include "board/spi_bus.h"
#include "display/display.h"
#include "display/panel.h"
#include "display/png_frame.h"
#include "util/log.h"

// Paged drawing: the 7-colour driver uses 4 bits per pixel, so 16 KB is 40 rows a page.
#define MAX_DISPLAY_BUFFER_SIZE 16000
#define MAX_HEIGHT(EPD) \
  (EPD::HEIGHT <= (MAX_DISPLAY_BUFFER_SIZE * 2) / EPD::WIDTH ? EPD::HEIGHT : (MAX_DISPLAY_BUFFER_SIZE * 2) / EPD::WIDTH)

static GxEPD2_7C<GxEPD2_730c_GDEP073E01, MAX_HEIGHT(GxEPD2_730c_GDEP073E01)> epd(
    GxEPD2_730c_GDEP073E01(EPD_CS_PIN, EPD_DC_PIN, EPD_RES_PIN, EPD_BUSY_PIN));

namespace display {

static bool s_ready = false;

static void begin() {
  if (s_ready) return;
  epd.epd2.selectSPI(spiBus(), SPISettings(2000000, MSBFIRST, SPI_MODE0));
  epd.init(0);
  epd.setRotation(0);
  s_ready = true;
}

const Style& style() {
  static const Style s{SCREEN_WIDTH, SCREEN_HEIGHT, 1, 0, &FreeSansBold18pt7b, &FreeSansBold24pt7b, &FreeSans12pt7b,
                       GxEPD_BLACK, GxEPD_WHITE};
  return s;
}

void present(const std::function<void(Adafruit_GFX&)>& draw) {
  begin();
  epd.setFullWindow();
  epd.firstPage();
  do {
    draw(epd);
  } while (epd.nextPage());
}

// ── Photos ──────────────────────────────────────────────────────────────────────

// Palette indices in the frame buffer, and their panel colours. The app's PNGs use the
// panel's device colours (shared/presets.json); any other colour maps to the nearest.
enum : uint8_t { PAL_BLACK, PAL_WHITE, PAL_GREEN, PAL_BLUE, PAL_RED, PAL_YELLOW, PAL_ORANGE };
static const uint16_t PALETTE_TO_EPD[] = {GxEPD_BLACK, GxEPD_WHITE,  GxEPD_GREEN, GxEPD_BLUE,
                                          GxEPD_RED,   GxEPD_YELLOW, GxEPD_ORANGE};
static const uint8_t PALETTE_RGB[][3] = {{0, 0, 0},   {255, 255, 255}, {0, 255, 0},  {0, 0, 255},
                                         {255, 0, 0}, {255, 255, 0},   {255, 128, 0}};
// How bright each one looks on the panel (Rec. 601 luma of the spectra6 `color`s in
// shared/presets.json; orange, which the app never sends, between red and yellow), and
// halfway between its black and white: the battery number goes white below that.
static const uint8_t PALETTE_BRIGHTNESS[] = {37, 202, 97, 73, 59, 177, 118};
static const uint8_t kDarkBelow = 120;

static uint8_t* s_frame = nullptr;  // one palette index per pixel, in PSRAM

static uint8_t nearest(uint8_t r, uint8_t g, uint8_t b) {
  uint32_t best = UINT32_MAX;
  uint8_t idx = PAL_WHITE;
  for (uint8_t i = 0; i < 7; i++) {
    const int32_t dr = r - PALETTE_RGB[i][0], dg = g - PALETTE_RGB[i][1], db = b - PALETTE_RGB[i][2];
    const uint32_t d = dr * dr + dg * dg + db * db;
    if (d < best) {
      best = d;
      idx = i;
    }
  }
  return idx;
}

bool decodePhoto(const char* path) {
  if (!s_frame) s_frame = static_cast<uint8_t*>(heap_caps_malloc(SCREEN_WIDTH * SCREEN_HEIGHT, MALLOC_CAP_SPIRAM));
  if (!s_frame) {
    LOGLN("display: no PSRAM for the frame buffer");
    return false;
  }
  memset(s_frame, PAL_WHITE, SCREEN_WIDTH * SCREEN_HEIGHT);
  return decodePng(path, s_frame, SCREEN_WIDTH, SCREEN_HEIGHT, nearest);
}

// The battery number: the classic GFX font, whose digits and % are 5 × 7 pixels with a
// 6-pixel advance (about 1.4 mm tall on this panel), so it reads up close but not from
// across the room. Its digits' top-left, 4 pixels in from the corner.
static const int kGlyphH = 7, kAdvance = 6, kInset = 4;
static const int kNumberX = kInset, kNumberY = SCREEN_HEIGHT - kInset - kGlyphH;
static const int kDot = 5, kDotGap = 2;  // the failed-check mark after it

void showPhoto(int batteryPct, overlay::Battery battery, bool checkFailed) {
  begin();
  photoShown();
  const bool asNumber = battery == overlay::Battery::number;
  char number[8] = "";
  if (asNumber && batteryPct >= 0) snprintf(number, sizeof number, "%d%%", batteryPct);
  const int numberW = number[0] ? static_cast<int>(strlen(number)) * kAdvance - 1 : 0;
  // White digits over a dark part of the photo, black over a light one (the photo just
  // around them included).
  const bool white = number[0] && overlay::darkUnder(s_frame, SCREEN_WIDTH, SCREEN_HEIGHT, kNumberX - 1, kNumberY - 1,
                                                     numberW + 2, kGlyphH + 2, PALETTE_BRIGHTNESS,
                                                     sizeof PALETTE_BRIGHTNESS, kDarkBelow);
  epd.setFullWindow();
  epd.firstPage();
  do {
    epd.fillScreen(GxEPD_WHITE);
    for (int y = 0; y < SCREEN_HEIGHT; y++) {
      const uint8_t* row = s_frame + y * SCREEN_WIDTH;
      for (int x = 0; x < SCREEN_WIDTH; x++) {
        if (row[x] != PAL_WHITE) epd.drawPixel(x, y, PALETTE_TO_EPD[row[x]]);
      }
    }
    if (!asNumber) {
      // The bar: the bottom row, black for the charge left, white for the rest; the
      // failed-check mark over its left end.
      if (batteryPct >= 0) {
        const int left = overlay::barLength(SCREEN_WIDTH, batteryPct);
        for (int x = 0; x < SCREEN_WIDTH; x++) epd.drawPixel(x, SCREEN_HEIGHT - 1, x < left ? GxEPD_BLACK : GxEPD_WHITE);
      }
      if (checkFailed) epd.fillRect(0, SCREEN_HEIGHT - 4, 24, 4, GxEPD_RED);
    } else {
      if (number[0]) {
        epd.setFont(nullptr);
        epd.setTextSize(1);
        epd.setTextColor(white ? GxEPD_WHITE : GxEPD_BLACK);  // no background: the photo shows between
        epd.setCursor(kNumberX, kNumberY);
        epd.print(number);
      }
      // The failed-check mark: a small red dot just after the number, level with it.
      if (checkFailed) {
        epd.fillRect(number[0] ? kNumberX + numberW + kDotGap : kNumberX, kNumberY + 1, kDot, kDot, GxEPD_RED);
      }
    }
  } while (epd.nextPage());
  LOGF("display: photo shown (battery %s)\n", asNumber ? "number" : "bar");
}

void sleep() {
  if (s_ready) epd.hibernate();
  s_ready = false;
}

}  // namespace display
