// The e-paper: photos and the frame's own screens (PLAN.md §9.1–9.2). A refresh is slow
// (~20 s on the E1002's Spectra 6, a few seconds on the E1003), so the same screen is
// never drawn twice in a row. Each board has its own panel (display/e1002/, e1003/).
#pragma once
#include <Arduino.h>

#include "core/overlay.h"

namespace display {

// Decodes a PNG from the card into the PSRAM frame buffer (the card must be mounted).
bool decodePhoto(const char* path);
// Draws the decoded photo with the battery over it (none if batteryPct is negative): a
// black and white line along the bottom, or a small number in the bottom-left corner.
// After a failed check, a small mark: at the bar's left end, or after the number (red on
// the E1002; black, or the number's colour, on the E1003).
void showPhoto(int batteryPct, overlay::Battery battery, bool checkFailed);

// The frame's own screens. Each is drawn only if it isn't already showing.
// Setup (PAIRING): the name, its 4 characters and the Bluetooth code, large.
void showSetup(const String& suffix, const String& name, uint32_t passkey);
// After setup timed out: no code (it's no longer valid), how to start again.
void showSetupAsleep(const String& suffix, const String& name);
void showReady();
void showRemoved();
void showNoCard();
void showCardUnreadable();
void showError(const char* line1, const char* line2);

// Before deep sleep.
void sleep();

// Forget what's showing (after a factory reset, a new photo list).
void forgetShown();

}  // namespace display
