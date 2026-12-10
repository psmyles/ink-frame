#include "board.h"

#include <Arduino.h>
#include <driver/gpio.h>

namespace board {

#if defined(BOARD_E1003)
// Driven before deep sleep and held there: the ESP32-S3 lets go of ordinary output pins
// when it sleeps unless they're held. Off, with its level.
static const struct {
  uint8_t pin;
  uint8_t level;
} kSleepPins[] = {
    {EPD_ITE_EN_PIN, LOW}, {EPD_PANEL_EN_PIN, LOW}, {SD_EN_PIN, LOW},
    {BATTERY_ENABLE_PIN, LOW}, {LED_PIN, HIGH}, {TOUCH_RST_PIN, LOW},
};

void wake() {
  for (const auto& p : kSleepPins) gpio_hold_dis(static_cast<gpio_num_t>(p.pin));
  gpio_deep_sleep_hold_dis();
  pinMode(LED_PIN, OUTPUT);
  digitalWrite(LED_PIN, HIGH);
}

void sleep() {
  for (const auto& p : kSleepPins) {
    pinMode(p.pin, OUTPUT);
    digitalWrite(p.pin, p.level);
    gpio_hold_en(static_cast<gpio_num_t>(p.pin));
  }
  gpio_deep_sleep_hold_en();
}
#else
// The E1002 has always slept with its pins as they are.
void wake() {}
void sleep() {}
#endif

}  // namespace board
