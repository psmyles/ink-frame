// Inside display/: photos from the card into a frame buffer of one byte per pixel (each
// board's palette index or grey level).
#pragma once
#include <stdint.h>

namespace display {

// A pixel's colour → the frame buffer's value for it.
using PixelMap = uint8_t (*)(uint8_t r, uint8_t g, uint8_t b);

// Decodes a PNG from the card (it must be mounted) into frame: width × height bytes, row
// by row; pixels the PNG doesn't cover keep their value. False if it can't be read, or is
// larger than the frame or has rows too wide to decode.
bool decodePng(const char* path, uint8_t* frame, int width, int height, PixelMap map);

}  // namespace display
