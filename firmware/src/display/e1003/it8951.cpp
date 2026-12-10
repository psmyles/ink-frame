#include "it8951.h"

#include "board/board.h"
#include "util/log.h"

namespace it8951 {

static const uint16_t kCmdSysRun = 0x0001, kCmdSleep = 0x0003, kCmdRegRead = 0x0010, kCmdRegWrite = 0x0011,
                      kCmdLoadArea = 0x0021, kCmdLoadEnd = 0x0022, kCmdDisplayArea = 0x0034, kCmdVcom = 0x0039,
                      kCmdTemperature = 0x0040, kCmdDeviceInfo = 0x0302;
static const uint16_t kRegLoadAddress = 0x0208;  // LISAR: where loaded pixels go (low word, then high)
static const uint16_t kRegLutBusy = 0x1224;      // LUTAFSR: non-zero while a refresh runs
static const uint16_t kPreambleCommand = 0x6000, kPreambleWrite = 0x0000, kPreambleRead = 0x1000;
static const uint16_t k8bpp = 3, kBigEndian = 1;  // the load format: a byte per pixel
// Seeed's E1003 examples run the bus at 10 MHz: a whole frame takes about 2 s.
static const SPISettings kSpi(10000000, MSBFIRST, SPI_MODE0);

static SPIClass* s_spi = nullptr;
static uint16_t s_width = 0, s_height = 0;
static uint32_t s_imageAddress = 0;
static bool s_timedOut = false;
static uint8_t s_row[SCREEN_WIDTH];

// HRDY: high once the controller takes the next word.
static bool waitReady(uint32_t timeoutMs = 3000) {
  if (digitalRead(EPD_HRDY_PIN) == HIGH) return true;
  const uint32_t t0 = millis();
  while (digitalRead(EPD_HRDY_PIN) == LOW) {
    if (millis() - t0 > timeoutMs) {
      if (!s_timedOut) LOGLN("it8951: not ready (HRDY low)");
      s_timedOut = true;
      return false;
    }
    delayMicroseconds(20);
  }
  return true;
}

static void start(uint16_t preamble) {
  s_spi->beginTransaction(kSpi);
  digitalWrite(EPD_CS_PIN, LOW);
  waitReady();
  s_spi->transfer16(preamble);
  waitReady();
}

static void finish() {
  digitalWrite(EPD_CS_PIN, HIGH);
  s_spi->endTransaction();
}

static void command(uint16_t c) {
  start(kPreambleCommand);
  s_spi->transfer16(c);
  finish();
}

static void write(uint16_t w) {
  start(kPreambleWrite);
  s_spi->transfer16(w);
  finish();
}

static void read(uint16_t* out, size_t n) {
  start(kPreambleRead);
  s_spi->transfer16(0);  // a dummy word first
  waitReady();
  for (size_t i = 0; i < n; i++) out[i] = s_spi->transfer16(0);
  finish();
}

static uint16_t readRegister(uint16_t reg) {
  command(kCmdRegRead);
  write(reg);
  uint16_t v = 0;
  read(&v, 1);
  return v;
}

static void writeRegister(uint16_t reg, uint16_t value) {
  command(kCmdRegWrite);
  write(reg);
  write(value);
}

static uint16_t readVcom() {
  command(kCmdVcom);
  write(0);  // get
  uint16_t v = 0;
  read(&v, 1);
  return v;
}

// Two characters a word, as the controller sends them.
static void words(const uint16_t* w, size_t n, char* out) {
  for (size_t i = 0; i < n; i++) {
    out[2 * i] = static_cast<char>(w[i] >> 8);
    out[2 * i + 1] = static_cast<char>(w[i] & 0xFF);
  }
  out[2 * n] = 0;
  for (size_t i = 0; i < 2 * n; i++) {
    if (out[i] != 0 && (out[i] < 32 || out[i] > 126)) out[i] = '?';
  }
}

static bool waitIdle(uint32_t timeoutMs) {
  const uint32_t t0 = millis();
  while (readRegister(kRegLutBusy) != 0) {
    if (s_timedOut || millis() - t0 > timeoutMs) {
      LOGLN("it8951: refresh didn't finish");
      return false;
    }
    delay(20);
  }
  return true;
}

bool begin(SPIClass& spi, uint16_t vcomMv) {
  s_spi = &spi;
  s_timedOut = false;
  digitalWrite(EPD_RES_PIN, LOW);
  delay(10);
  digitalWrite(EPD_RES_PIN, HIGH);
  if (!waitReady(3000)) return false;
  command(kCmdSysRun);

  // Panel size, image memory address, firmware and waveform (LUT) names.
  uint16_t info[20] = {};
  command(kCmdDeviceInfo);
  read(info, 20);
  s_width = info[0];
  s_height = info[1];
  s_imageAddress = info[2] | (static_cast<uint32_t>(info[3]) << 16);
  char fw[17], lut[17];
  words(info + 4, 8, fw);
  words(info + 12, 8, lut);
  if (s_timedOut || s_width == 0 || s_height == 0) {
    LOGLN("it8951: no answer");
    return false;
  }

  // VCOM is the panel's own (on its label); Seeed's examples set -1.40 V for the E1003.
  // Written only when it differs (some controllers keep their stored value regardless).
  uint16_t vcom = readVcom();
  if (vcom != vcomMv) {
    command(kCmdVcom);
    write(1);  // set
    write(vcomMv);
    const uint16_t was = vcom;
    vcom = readVcom();
    LOGF("it8951: VCOM %u -> %u mV (asked %u)\n", was, vcom, vcomMv);
  }
  LOGF("it8951: panel %ux%u, image memory 0x%06lx, firmware \"%s\", waveform \"%s\", VCOM -%u mV\n", s_width,
       s_height, static_cast<unsigned long>(s_imageAddress), fw, lut, vcom);
  if (s_width != SCREEN_WIDTH || s_height != SCREEN_HEIGHT) {
    LOGF("it8951: expected a %dx%d panel\n", SCREEN_WIDTH, SCREEN_HEIGHT);
    return false;
  }
  return !s_timedOut;
}

bool load(const uint8_t* levels, int width, int height) {
  if (!s_spi || width != s_width || height != s_height) return false;
  writeRegister(kRegLoadAddress + 2, static_cast<uint16_t>(s_imageAddress >> 16));
  writeRegister(kRegLoadAddress, static_cast<uint16_t>(s_imageAddress & 0xFFFF));
  command(kCmdLoadArea);
  write((kBigEndian << 8) | (k8bpp << 4));  // no rotation
  write(0);
  write(0);
  write(width);
  write(height);
  const uint32_t t0 = millis();
  start(kPreambleWrite);
  for (int y = 0; y < height; y++) {
    const uint8_t* src = levels + y * width;
    // Mirrored: the panel's first column is the picture's last. 0–15 → 0–255.
    for (int x = 0; x < width; x++) s_row[x] = src[width - 1 - x] * 17;
    s_spi->writeBytes(s_row, width);
  }
  finish();
  command(kCmdLoadEnd);
  LOGF("it8951: frame sent in %lu ms\n", static_cast<unsigned long>(millis() - t0));
  return !s_timedOut;
}

bool refresh(Mode mode, int temperatureC) {
  if (!s_spi) return false;
  // The controller picks its waveform by temperature, and skips the refresh without one.
  command(kCmdTemperature);
  write(1);  // set
  write(static_cast<uint16_t>(temperatureC));
  const uint32_t t0 = millis();
  command(kCmdDisplayArea);
  write(0);
  write(0);
  write(s_width);
  write(s_height);
  write(static_cast<uint16_t>(mode));
  waitReady(15000);
  const bool ok = waitIdle(15000);
  LOGF("it8951: %s refresh in %lu ms (%d °C)\n", mode == Mode::init ? "clearing" : "16-grey",
       static_cast<unsigned long>(millis() - t0), temperatureC);
  return ok && !s_timedOut;
}

void sleep() {
  if (!s_spi) return;
  if (!s_timedOut) waitIdle(15000);
  command(kCmdSleep);
  s_spi = nullptr;
}

}  // namespace it8951
