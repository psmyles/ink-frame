// The frame's own screens (setup, Ready, errors), the same on every panel: laid out in
// the E1002's pixels and scaled by the panel's Style.
#include "display.h"
#include "panel.h"

namespace display {

// What's on the panel, kept through deep sleep so the same screen isn't redrawn.
enum Shown : uint8_t { kNothing, kPhoto, kSetup, kReady, kRemoved, kNoCard, kCardUnreadable, kError };
RTC_DATA_ATTR static uint8_t s_shown = kNothing;
RTC_DATA_ATTR static uint32_t s_shownKey = 0;

static uint32_t hash(const String& s) {
  uint32_t h = 2166136261u;
  for (size_t i = 0; i < s.length(); i++) h = (h ^ static_cast<uint8_t>(s[i])) * 16777619u;
  return h;
}

static bool already(uint8_t what, uint32_t key = 0) {
  if (s_shown == what && s_shownKey == key) return true;
  s_shown = what;
  s_shownKey = key;
  return false;
}

void forgetShown() { s_shown = kNothing; }
void photoShown() { s_shown = kPhoto; }

// ── Layout, in E1002 pixels (800 × 480) ─────────────────────────────────────────

static int X(int x) { return style().width / 2 + (x - 400) * style().scale; }
static int Y(int y) { return style().top + y * style().scale; }
static int S(int n) { return n * style().scale; }

// Text centred on x = cx (the screen's middle by default), baseline at y.
static void centered(Adafruit_GFX& g, const char* text, int y, const GFXfont* font, int cx = 400) {
  g.setFont(font);
  g.setTextSize(1);
  g.setTextColor(style().black);
  int16_t x1, y1;
  uint16_t w, h;
  g.getTextBounds(text, 0, Y(y), &x1, &y1, &w, &h);
  g.setCursor(X(cx) - static_cast<int>(w) / 2 - x1, Y(y));
  g.print(text);
}

// A framed box, like the app's "Is this your frame?" (app-flow §6.1): a 2-pixel rounded
// outline.
static void box(Adafruit_GFX& g, int x, int y, int w, int h) {
  for (int i = 0; i < S(2); i++) g.drawRoundRect(X(x) + i, Y(y) + i, S(w) - 2 * i, S(h) - 2 * i, S(12) - i, style().black);
}

// A title, up to three lines of text, and an optional big word (the frame's XXXX).
static void screen(const char* title, const char* big, const char* l1, const char* l2 = nullptr,
                   const char* l3 = nullptr) {
  present([&](Adafruit_GFX& g) {
    const Style& st = style();
    g.fillScreen(st.white);
    int y = big ? 120 : 170;
    centered(g, title, y, st.title);
    y += 40;
    if (big) {
      box(g, 400 - 120, y + 2, 240, 84);
      centered(g, big, y + 62, st.big);
      y += 130;
    } else {
      y += 30;
    }
    for (const char* l : {l1, l2, l3}) {
      if (!l) continue;
      centered(g, l, y, st.body);
      y += 36;
    }
  });
}

// ── Screens ─────────────────────────────────────────────────────────────────────

void showSetup(const String& suffix, const String& name, uint32_t passkey) {
  char code[8];
  snprintf(code, sizeof code, "%03u %03u", static_cast<unsigned>(passkey / 1000), static_cast<unsigned>(passkey % 1000));
  if (already(kSetup, hash(suffix + code))) return;
  present([&](Adafruit_GFX& g) {
    const Style& st = style();
    g.fillScreen(st.white);
    centered(g, name.c_str(), 80, st.title);
    // The 4 characters the app asks you to match, and the code your phone asks for.
    const int w1 = 220, w2 = 300, gap = 40, x1 = (800 - w1 - gap - w2) / 2, x2 = x1 + w1 + gap;
    box(g, x1, 115, w1, 90);
    box(g, x2, 115, w2, 90);
    centered(g, suffix.c_str(), 178, st.big, x1 + w1 / 2);
    centered(g, code, 178, st.big, x2 + w2 / 2);
    centered(g, "This frame", 240, st.body, x1 + w1 / 2);
    centered(g, "Code", 240, st.body, x2 + w2 / 2);
    centered(g, "Open the Ink Frame app and choose Set up a frame,", 310, st.body);
    centered(g, "or Connect the frame in an album you already have.", 346, st.body);
    centered(g, "Your phone asks for the code.", 382, st.body);
  });
}

void showSetupAsleep(const String& suffix, const String& name) {
  if (already(kSetup, hash(suffix + "asleep"))) return;
  screen(name.c_str(), suffix.c_str(), "Asleep to save battery.", "Press the green button to set it up.");
}

void showReady() {
  if (already(kReady)) return;
  screen("Ready", nullptr, "Add photos to its album in the Ink Frame app.",
         "They appear at the frame's next check, or press its green button.");
}

void showRemoved() {
  if (already(kRemoved)) return;
  // Its album was deleted, or the frame was disconnected from it (410).
  screen("Not connected to an album", nullptr, "Hold the green button for 3 seconds,",
         "then connect it in the Ink Frame app.");
}

void showNoCard() {
  if (already(kNoCard)) return;
  screen("No memory card", nullptr, "Put a microSD card in the frame,", "then press the green button.");
}

void showCardUnreadable() {
  if (already(kCardUnreadable)) return;
  screen("Can't read the memory card", nullptr, "Erase it when you connect the frame in the app,",
         "or format it as FAT32 on a computer.", "Then press the green button.");
}

void showError(const char* line1, const char* line2) {
  if (already(kError, hash(String(line1) + line2))) return;
  screen("Something went wrong", nullptr, line1, line2);
}

}  // namespace display
