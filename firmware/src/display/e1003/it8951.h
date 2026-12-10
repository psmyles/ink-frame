// The ITE IT8951 e-paper controller on SPI, as on the E1003 (10.3" ED103TC2, 16 greys).
// After Seeed's E1003 drivers (Seeed_GxEPD2 examples/GxEPD2_reTerminal_E1003*): every
// transfer starts with a 16-bit preamble (0x6000 command, 0x0000 write, 0x1000 read), and
// HRDY must be high before each word.
#pragma once
#include <SPI.h>

namespace it8951 {

// INIT clears the panel to white through a few flashes (it removes ghosting); GC16 draws
// the loaded picture in 16 greys.
enum class Mode : uint16_t { init = 0, gc16 = 2 };

// Resets and starts the controller (its power must be on: board/spi_bus), reads its
// panel size and image memory, and checks VCOM. False if it doesn't answer.
bool begin(SPIClass& spi, uint16_t vcomMv);
// Sends a whole frame: one grey level per pixel (0 black … 15 white), width × height,
// row by row. The panel's columns run right to left, so rows go out mirrored.
bool load(const uint8_t* levels, int width, int height);
// Refreshes the whole panel from the loaded frame and waits until it's done.
bool refresh(Mode mode, int temperatureC);
// Waits for any refresh to finish, then puts the controller to sleep; its power can go
// off after that (the picture stays).
void sleep();

}  // namespace it8951
