// "Automatic": the default processing (app-flow §3.3.1, PLAN.md §8.3).
//
// Built from opendithering's approach (tune per photo by running the real pipeline
// against the source) with changes that measured closer to the original on real
// photos (app/test/imaging/fidelity_bench_test.dart):
// - the photo's black and white map to the panel's, per channel in linear light
//   (media-relative), instead of scaling luminance only;
// - error is diffused in linear light, the way the eye blends dots;
// - the tuner minimises the fidelity score (lib/imaging/fidelity.dart) directly,
//   instead of matching mean chroma.

import 'dart:math' as math;
import 'dart:typed_data';

import 'fidelity.dart';
import 'grey_tone.dart';
import 'od_pipeline.dart';
import 'palette.dart';
import 'resize.dart';

/// The untuned starting point: faithful mapping, no creative adjustments.
const OdSettings faithful = OdSettings(
  saturation: 1,
  strength: 0,
  highlightCompress: 1,
  errorSpace: ColorSpace.linear,
  distSpace: ColorSpace.oklab,
  rangeMapping: RangeMapping.mediaRelativeNeutral,
);

/// [faithful] for a greyscale panel: lightness spread evenly over its greys, its
/// tone left as it is (Adjust's tone sliders work on [OdSettings.greyTone]).
const OdSettings faithfulGrey = OdSettings(
  saturation: 1,
  strength: 0,
  highlightCompress: 1,
  errorSpace: ColorSpace.linear,
  distSpace: ColorSpace.oklab,
  rangeMapping: RangeMapping.lightness,
  greyTone: GreyTone.neutral,
);

/// The untuned starting point for [palette]'s panel.
OdSettings faithfulFor(Palette palette) => palette.isGrey ? faithfulGrey : faithful;

/// The most pixels Automatic's search works on (it runs the pipeline ~30 times):
/// about the E1002's half size (400×240), so a larger panel costs no more time. On
/// the E1003's 1872×1404 (half size 936×702) it found the same settings on 6 of 6
/// photos in 1.2 s instead of 8.1 s (before grey panels got [autoGreyTone], which
/// measures the photo on a copy of this size instead).
const tuneMaxPixels = 100000;

/// Per-photo settings for [rgba] (already at the display size).
/// - Colour panels: the frame's picture closest to the photo. Searches exposure,
///   colour, contrast and shadow lift on a half-size copy, smaller if that's over
///   [maxPixels] (~0.7 s per photo on a desktop).
/// - Greyscale panels: the user's look rather than the closest picture (muted on the
///   E1003's narrow range): [autoGreyTone] on the same copy, no search (~20 ms).
OdSettings autoSettings(Uint8List rgba, int w, int h, Palette palette, {OdSettings? base, int maxPixels = tuneMaxPixels}) {
  base ??= faithfulFor(palette);
  var hw = w ~/ 2, hh = h ~/ 2;
  if (hw * hh > maxPixels) {
    final f = math.sqrt(maxPixels / (hw * hh));
    hw = (hw * f).round();
    hh = (hh * f).round();
  }
  final small = cropResize(rgba, w, h, CropRect(0, 0, w.toDouble(), h.toDouble()), hw, hh);
  if (base.greyTone != null && palette.isGrey) return base.copyWith(greyTone: autoGreyTone(small, hw, hh));
  final fid = Fidelity(small, hw, hh, palette, sigma: 0.75, lightnessMapped: base.rangeMapping == RangeMapping.lightness);
  double score(OdSettings s) => fid.score(runPipeline(small, hw, hh, palette, s));

  var best = base;
  var bestScore = score(base);
  final steps = <(List<double>, OdSettings Function(OdSettings, double))>[
    ([0.9, 0.95, 1.05, 1.1, 1.2], (s, v) => s.copyWith(exposure: v)),
    // Colour means nothing on a greyscale panel (its photos are lightness only).
    if (!palette.isGrey) ([0.9, 1.1, 1.2, 1.35], (s, v) => s.copyWith(saturation: v)),
    ([0.2, 0.4, 0.6], (s, v) => s.copyWith(strength: v, highlightCompress: 1.5)),
    (
      [0.1, 0.2, 0.3],
      (s, v) => s.strength == 0 ? s.copyWith(shadowBoost: v, strength: 1, highlightCompress: 1) : s.copyWith(shadowBoost: v),
    ),
  ];
  for (var round = 0; round < 2; round++) {
    for (final (values, apply) in steps) {
      for (final v in values) {
        final c = apply(best, v);
        final sc = score(c);
        if (sc < bestScore - 0.01) {
          bestScore = sc;
          best = c;
        }
      }
    }
  }
  return best;
}
