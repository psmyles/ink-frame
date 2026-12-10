// The board this firmware is built for: platformio.ini defines BOARD_E1002 or BOARD_E1003,
// and each has its own pins header (PLAN.md §9.1: one header per model).
#pragma once

#if defined(BOARD_E1003)
#include "e1003.h"
#elif defined(BOARD_E1002)
#include "e1002.h"
#else
#error "Define BOARD_E1002 or BOARD_E1003 (platformio.ini)"
#endif

namespace board {

// First thing after a wake: releases the pins held through deep sleep.
void wake();
// Last thing before deep sleep: the display controller and the card off, unused parts
// held in a state that draws nothing.
void sleep();

}  // namespace board
