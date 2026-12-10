#include "png_frame.h"

#include <PNGdec.h>
#include <SD.h>

#include "board/board.h"
#include "util/log.h"

namespace display {

static PNG s_png;
static File s_pngFile;
static uint8_t* s_frame = nullptr;
static int s_width = 0, s_height = 0;
static PixelMap s_map = nullptr;
static uint16_t s_line[SCREEN_WIDTH];  // one decoded row (too big for the stack on the E1003)

static void* pngOpen(const char* name, int32_t* size) {
  if (s_pngFile) s_pngFile.close();
  s_pngFile = SD.open(name, FILE_READ);
  if (!s_pngFile) return nullptr;
  *size = s_pngFile.size();
  return &s_pngFile;
}
static void pngClose(void*) {
  if (s_pngFile) s_pngFile.close();
}
static int32_t pngRead(PNGFILE*, uint8_t* buf, int32_t len) { return s_pngFile ? s_pngFile.read(buf, len) : 0; }
static int32_t pngSeek(PNGFILE*, int32_t pos) { return s_pngFile ? s_pngFile.seek(pos) : 0; }

static int pngDraw(PNGDRAW* d) {
  s_png.getLineAsRGB565(d, s_line, PNG_RGB565_LITTLE_ENDIAN, 0xffffffff);
  if (!s_frame || d->y >= s_height) return 1;
  uint8_t* row = s_frame + d->y * s_width;
  for (int x = 0; x < d->iWidth && x < s_width; x++) {
    const uint16_t p = s_line[x];
    row[x] = s_map(((p >> 11) & 0x1F) << 3, ((p >> 5) & 0x3F) << 2, (p & 0x1F) << 3);
  }
  return 1;
}

bool decodePng(const char* path, uint8_t* frame, int width, int height, PixelMap map) {
  s_frame = frame;
  s_width = width;
  s_height = height;
  s_map = map;
  digitalWrite(EPD_CS_PIN, HIGH);
  int rc = s_png.open(path, pngOpen, pngClose, pngRead, pngSeek, pngDraw);
  if (rc != PNG_SUCCESS) {
    LOGF("display: can't open %s (%d)\n", path, rc);
    pngClose(nullptr);
    return false;
  }
  // PNGdec keeps two rows in a fixed buffer (PNG_MAX_BUFFERED_PIXELS) but checks only one
  // against it: refuse anything larger than the screen or with rows too wide for it
  // (a 16-bit one, say) rather than let it overwrite memory.
  static const uint8_t kChannels[] = {1, 0, 3, 1, 2, 0, 4};  // by PNG colour type
  const int type = s_png.getPixelType();
  const int channels = type >= 0 && type <= 6 ? kChannels[type] : 0;
  const int w = s_png.getWidth(), h = s_png.getHeight();
  const int pitch = (w * channels * s_png.getBpp() + 7) / 8;
  if (channels == 0 || w > width || h > height || w > SCREEN_WIDTH || (pitch + 1) * 2 > PNG_MAX_BUFFERED_PIXELS) {
    LOGF("display: %s is %dx%d, type %d, %d bits: not drawn\n", path, w, h, type, s_png.getBpp());
    s_png.close();
    pngClose(nullptr);
    return false;
  }
  rc = s_png.decode(nullptr, 0);
  s_png.close();
  if (rc != PNG_SUCCESS) LOGF("display: can't decode %s (%d)\n", path, rc);
  return rc == PNG_SUCCESS;
}

}  // namespace display
