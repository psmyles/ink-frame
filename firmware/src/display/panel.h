// Inside display/: what each board's panel provides (display/e1002/, display/e1003/; one is
// built, platformio.ini) and what they share (screens.cpp, png_frame.cpp).
#pragma once
#include <Adafruit_GFX.h>

#include <functional>

namespace display {

// How the frame's own screens are laid out on this panel. They're designed on the E1002's
// 800 × 480 pixels; a bigger panel scales that and centres it.
struct Style {
  int width, height;  // the panel's pixels
  int scale;          // E1002 pixels → this panel's (1 on the E1002, 2 on the E1003)
  int top;            // where the layout's first row lands
  const GFXfont* title;
  const GFXfont* big;
  const GFXfont* body;
  uint16_t black, white;
};
const Style& style();

// Draws a whole screen: `draw` paints the panel's canvas (more than once on a paged one),
// then the panel refreshes.
void present(const std::function<void(Adafruit_GFX&)>& draw);

// A photo was just drawn (screens.cpp keeps track of what's showing).
void photoShown();

}  // namespace display
