// Seeed reTerminal E1003: ESP32-S3, 8 MB PSRAM, 32 MB flash, 10.3" ED103TC2 e-paper
// (1872 × 1404, 16 greys) behind an ITE IT8951 controller, microSD on the display's SPI
// bus, 3000 mAh battery, GT911 touch (unused). Pins from Seeed's E1003 examples and wiki
// (Seeed_GxEPD2 examples/GxEPD2_reTerminal_E1003*, the Arduino and ESPHome cookbooks).
#pragma once

#define BOARD_HW_PREFIX "e1003"  // hw_id: "e1003-<base MAC>"

// ePaper: the IT8951 on SPI. No D/C line; it answers on MISO.
#define EPD_SCK_PIN 7
#define EPD_MISO_PIN 8
#define EPD_MOSI_PIN 9
#define EPD_CS_PIN 10
#define EPD_PANEL_EN_PIN 11  // the panel's power (Seeed: TFT_ENABLE)
#define EPD_RES_PIN 12
#define EPD_HRDY_PIN 13      // the IT8951's HRDY: HIGH = ready for the next word
#define EPD_ITE_EN_PIN 21    // the IT8951's power

// microSD (shares the SPI bus with the display)
#define SD_MISO_PIN 8
#define SD_CS_PIN 14
#define SD_DET_PIN 15  // LOW = card inserted
#define SD_EN_PIN 39   // power for the card slot (GPIO16 on the E1002)

// Battery: GPIO40 high connects a divider that halves the cell's voltage onto GPIO1.
#define BATTERY_ADC_PIN 1
#define BATTERY_ENABLE_PIN 40  // GPIO21 on the E1002
#define BATTERY_DIVIDER_RATIO 2

// Buttons (active LOW, internal pull-up)
#define GREEN_BUTTON 3
#define WHITE_BUTTON_RIGHT 4
#define WHITE_BUTTON_LEFT 5

// I2C: the SHT40 temperature sensor (the display's waveform depends on temperature), and
// the RTC and touch controller (unused).
#define I2C_SDA_PIN 19
#define I2C_SCL_PIN 20
#define SHT40_ADDRESS 0x44

// Not used, but held in a known state through deep sleep: left floating they draw a
// few mA (the card's power and the touch controller's reset float high).
#define LED_PIN 16        // green status LED, LOW = on
#define TOUCH_RST_PIN 48  // GT911 reset, LOW = in reset

#define SCREEN_WIDTH 1872
#define SCREEN_HEIGHT 1404
