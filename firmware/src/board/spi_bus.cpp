#include "spi_bus.h"

#include <Arduino.h>

#include "board.h"

static SPIClass hspi(HSPI);

SPIClass& spiBus() { return hspi; }

void initSpiBus() {
#if defined(BOARD_E1003)
  // The IT8951 is powered for as long as the frame is awake: unpowered, it would load the
  // bus the card shares (board::sleep() turns it off).
  pinMode(EPD_ITE_EN_PIN, OUTPUT);
  digitalWrite(EPD_ITE_EN_PIN, HIGH);
  pinMode(EPD_PANEL_EN_PIN, OUTPUT);
  digitalWrite(EPD_PANEL_EN_PIN, HIGH);
  pinMode(EPD_HRDY_PIN, INPUT);
  pinMode(EPD_RES_PIN, OUTPUT);
  digitalWrite(EPD_RES_PIN, HIGH);
#else
  pinMode(EPD_RES_PIN, OUTPUT);
  pinMode(EPD_DC_PIN, OUTPUT);
#endif
  pinMode(EPD_CS_PIN, OUTPUT);
  digitalWrite(EPD_CS_PIN, HIGH);  // display deselected
  hspi.begin(EPD_SCK_PIN, SD_MISO_PIN, EPD_MOSI_PIN, -1);
}
