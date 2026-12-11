// The look for greyscale panels (PLAN.md §8.3 step 5b, §16 2026-12-11): the
// photo's lightness gets its black and white points, mid-tones, contrast and local
// detail set the way the user's own edits in GreyCard did on 17 photos, before the
// lightness mapping spreads it over the panel's greys. Without it, photos came out
// muted on the E1003: most of a photo landed on the middle greys.
//
// Works on CIE L* (0–100, here 0–1): what the user judged, and what the panel
// mapping is even in.

import 'dart:math' as math;
import 'dart:typed_data';

import 'color_space.dart';
import 'tone.dart' show lstarOf, luminanceOfLstar;

/// A grey photo's tone before the panel mapping: GreyCard's controls, in L*.
/// [GreyTone.neutral] changes nothing.
class GreyTone {
  const GreyTone({
    this.exposure = 0,
    this.black = 0,
    this.white = 100,
    this.shadows = 0,
    this.highlights = 0,
    this.midtones = 1,
    this.contrast = 1,
    this.toe = 1,
    this.shoulder = 1,
    this.detail = 1,
  });

  /// Stops, in linear light, before everything else.
  final double exposure;

  /// The L* that becomes black, and the one that becomes white (levels).
  final double black, white;

  /// Brighten (positive) or darken the dark and the light areas, as areas (their
  /// detail is kept). At most ±[maxArea], where the change stays monotonic.
  final double shadows, highlights;

  /// Power on lightness after levels: below 1 brightens the mid-tones.
  final double midtones;

  /// Slope at mid grey (an S-curve, ends fixed).
  final double contrast;

  /// How much of [contrast]'s steepening reaches the shadows: 1 all of it; less rolls
  /// the dark end off more gently, so the deep shadows keep some detail.
  final double toe;

  /// How much of [contrast]'s steepening reaches the highlights: 1 the same as the
  /// shadows; less rolls the light end off more gently, so a strong contrast doesn't
  /// blow the highlights out (a film's soft shoulder).
  final double shoulder;

  /// Gain on detail finer than [detailScale] of the photo's long side.
  final double detail;

  static const neutral = GreyTone();

  /// The largest [shadows]/[highlights] that keep the curve rising.
  static const maxArea = 0.14;

  /// The size of the "areas" that [shadows], [highlights] and [detail] work on, as a
  /// fraction of the long side (fitted: 2.5 %).
  static const detailScale = 0.025;

  bool get isNeutral =>
      exposure == 0 && black == 0 && white == 100 && shadows == 0 && highlights == 0 && midtones == 1 && contrast == 1 && detail == 1;

  bool get _local => shadows != 0 || highlights != 0 || detail != 1;

  GreyTone copyWith({
    double? exposure,
    double? black,
    double? white,
    double? shadows,
    double? highlights,
    double? midtones,
    double? contrast,
    double? toe,
    double? shoulder,
    double? detail,
  }) =>
      GreyTone(
        exposure: exposure ?? this.exposure,
        black: black ?? this.black,
        white: white ?? this.white,
        shadows: shadows ?? this.shadows,
        highlights: highlights ?? this.highlights,
        midtones: midtones ?? this.midtones,
        contrast: contrast ?? this.contrast,
        toe: toe ?? this.toe,
        shoulder: shoulder ?? this.shoulder,
        detail: detail ?? this.detail,
      );

  @override
  String toString() => 'GreyTone(exposure: $exposure, black: ${black.toStringAsFixed(1)}, white: ${white.toStringAsFixed(1)}, '
      'shadows: $shadows, highlights: $highlights, midtones: ${midtones.toStringAsFixed(3)}, contrast: $contrast, toe: $toe, shoulder: $shoulder, detail: $detail)';
}

/// The look's contrast for the panel, chosen on the E1003's glass next to the photo on
/// an OLED monitor (PLAN.md §16 2026-12-11): the panel's 9:1 range looked flat with
/// the look alone, so the mid-tones get steeper (11 % of a photo pure black, 5 %
/// pure white, on the user's Img_19). The same 2.3 on the highlights blew them out:
/// they roll off with 1.6 (a [GreyTone.shoulder] of 0.46), and the shadows the same
/// way ([GreyTone.toe]), which kept texture in the deep shadows (pure black on the
/// darkest photos 23 % → 18 %) without lightening them overall.
const panelContrast = 2.3, panelToe = 0.46, panelShoulder = 0.46;

/// Automatic's tone for a photo (any size; a copy of ~100k pixels is plenty). The look
/// is fitted to the user's GreyCard edits of 17 photos (L* error to their exports 4.4,
/// against 6.7 for the photo as it is):
/// - black at the darkest 0.3 % (90 % of the way), white at the brightest 0.2 %
///   (80 % of the way: a dull photo isn't stretched all the way to white);
/// - a photo whose middle (median) lies below L* 47 after that is brightened 85 % of
///   the way there by [GreyTone.midtones] (never darkened: that made it worse);
/// - local detail ×1.3.
/// (Contrast came out at 1 and areas at 0: the levels and detail do that work.) Then
/// [panelContrast], so that the frame looks like the edited photo on a monitor.
GreyTone autoGreyTone(Uint8List rgba, int w, int h) {
  const bins = 1000;
  final hist = Int32List(bins + 1);
  final n = w * h;
  for (var i = 0; i < n; i++) {
    final y = 0.2126729 * srgbToLinear(rgba[i * 4]) + 0.7151522 * srgbToLinear(rgba[i * 4 + 1]) + 0.0721750 * srgbToLinear(rgba[i * 4 + 2]);
    hist[(lstarOf(y) * bins / 100).round().clamp(0, bins)]++;
  }
  double percentile(double p) {
    final want = p / 100 * n;
    var sum = 0;
    for (var b = 0; b <= bins; b++) {
      sum += hist[b];
      if (sum >= want) return b * 100 / bins;
    }
    return 100;
  }

  final lo = percentile(0.3), hi = percentile(99.8), median = percentile(50);
  var black = 0.9 * lo, white = hi + 0.2 * (100 - hi);
  // A nearly flat photo isn't blown up into noise: at least 40 L* between them.
  if (white - black < 40) {
    final mid = (white + black) / 2;
    black = math.max(0, mid - 20);
    white = black + 40;
  }
  final m = ((median - black) / (white - black)).clamp(0.02, 0.98);
  final target = m + 0.85 * (0.47 - m);
  // The power is kept at 0.6 or more: no photo in the set needed less (0.73), and a
  // night scene shouldn't turn into day.
  final midtones = target > m ? math.max(0.6, math.log(target) / math.log(m)) : 1.0;
  return GreyTone(black: black, white: white, midtones: midtones, contrast: panelContrast, toe: panelToe, shoulder: panelShoulder, detail: 1.3);
}

/// [tone] on a grey image (every pixel's R = G = B, as toLuminance leaves it), in
/// place. The result is still lightness on the photo's own 0–100 scale; the panel
/// mapping comes after.
void applyGreyTone(Uint8List rgba, int w, int h, GreyTone tone) {
  if (tone.isNeutral) return;
  final n = w * h;
  final gain = math.pow(2, tone.exposure).toDouble();
  final toL = Float32List.fromList([for (var v = 0; v < 256; v++) lstarOf(math.min(1.0, srgbToLinear(v) * gain)) / 100]);
  final l = Float32List(n);
  for (var i = 0; i < n; i++) {
    l[i] = toL[rgba[i * 4]];
  }

  // The final curve, from 0–1 lightness after levels and areas to sRGB: mid-tones
  // power, then contrast, then back to luminance.
  const steps = 4096;
  final out = Uint8List(steps + 1);
  for (var i = 0; i <= steps; i++) {
    final t = _contrast(math.pow(i / steps, tone.midtones).toDouble(), tone.contrast, 1 + (tone.contrast - 1) * tone.toe,
        1 + (tone.contrast - 1) * tone.shoulder);
    out[i] = linearToSrgb(luminanceOfLstar(t * 100));
  }

  final black = tone.black / 100, span = math.max(1e-3, (tone.white - tone.black) / 100);
  final s = tone.shadows.clamp(-GreyTone.maxArea, GreyTone.maxArea) * 27 / 4;
  final hl = tone.highlights.clamp(-GreyTone.maxArea, GreyTone.maxArea) * 27 / 4;
  final base = tone._local ? _GuidedBase(l, w, h, math.max(1, (GreyTone.detailScale * math.max(w, h)).round()), 0.012) : null;
  final ra = Float32List(w), rb = Float32List(w);
  for (var y = 0; y < h; y++) {
    base?.row(y, ra, rb);
    for (var x = 0; x < w; x++) {
      final i = y * w + x;
      double t;
      if (base == null) {
        t = (l[i] - black) / span;
      } else {
        final b = ra[x] * l[i] + rb[x];
        var tb = ((b - black) / span).clamp(0.0, 1.0);
        // Areas: a bump peaking at a third (shadows) or two thirds (highlights) of
        // the way up, zero at black and white.
        tb += s * tb * (1 - tb) * (1 - tb) + hl * tb * tb * (1 - tb);
        t = tb + tone.detail * (l[i] - b) / span;
      }
      final v = out[(t.clamp(0.0, 1.0) * steps).round()];
      rgba[i * 4] = rgba[i * 4 + 1] = rgba[i * 4 + 2] = v;
    }
  }
}

/// An S-curve with slope [c] at the middle and the ends fixed: a power on each half,
/// [c] at the middle blending smoothly into [ct] towards black and [ch] towards white
/// (so the slope at mid grey stays [c]; it rises everywhere for any of them from 0.4
/// to 4, and the two halves mirror each other). Close to GreyCard's contrast (its
/// 1.21 moves L* 10 → 5.9 and 30 → 26.2; this, to 7.1 and 27.0).
double _contrast(double t, double c, double ct, double ch) {
  double power(double t, double e) => t < 0.5 ? 0.5 * math.pow(2 * t, e) : 1 - 0.5 * math.pow(2 * (1 - t), e);
  final end = t < 0.5 ? ct : ch;
  if (c == end) return c == 1 ? t : power(t, c);
  final u = (t - 0.5).abs() / 0.5, w = u * u * (3 - 2 * u);
  return (1 - w) * power(t, c) + w * power(t, end);
}

/// The areas of an image: an edge-preserving blur (He et al.'s guided filter, the
/// image guiding itself), worked out on a copy at most a radius/8th the size and
/// interpolated back ("fast guided filter"), so it costs little memory at 1872×1404.
class _GuidedBase {
  _GuidedBase(Float32List l, this.w, this.h, int radius, double eps) {
    s = math.max(1, radius ~/ 8);
    lw = (w + s - 1) ~/ s;
    lh = (h + s - 1) ~/ s;
    final small = Float32List(lw * lh);
    for (var y = 0; y < lh; y++) {
      for (var x = 0; x < lw; x++) {
        var sum = 0.0;
        var count = 0;
        for (var yy = y * s; yy < math.min(h, (y + 1) * s); yy++) {
          for (var xx = x * s; xx < math.min(w, (x + 1) * s); xx++) {
            sum += l[yy * w + xx];
            count++;
          }
        }
        small[y * lw + x] = sum / count;
      }
    }
    final r = math.max(1, (radius / s).round());
    final sq = Float32List(lw * lh);
    for (var i = 0; i < sq.length; i++) {
      sq[i] = small[i] * small[i];
    }
    final mean = _box(small, lw, lh, r), meanSq = _box(sq, lw, lh, r);
    final a = Float32List(lw * lh), b = Float32List(lw * lh);
    for (var i = 0; i < a.length; i++) {
      final v = math.max(0.0, meanSq[i] - mean[i] * mean[i]);
      a[i] = v / (v + eps);
      b[i] = mean[i] - a[i] * mean[i];
    }
    this.a = _box(a, lw, lh, r);
    this.b = _box(b, lw, lh, r);
    // Where each full-size column falls between the copy's.
    x0 = Int32List(w);
    x1 = Int32List(w);
    dx = Float32List(w);
    for (var x = 0; x < w; x++) {
      final fx = ((x + 0.5) / s - 0.5).clamp(0.0, lw - 1.0);
      x0[x] = fx.floor();
      x1[x] = math.min(lw - 1, x0[x] + 1);
      dx[x] = fx - x0[x];
    }
    _ra = Float32List(lw);
    _rb = Float32List(lw);
  }

  final int w, h;
  late final int s, lw, lh;
  late final Float32List a, b, dx, _ra, _rb;
  late final Int32List x0, x1;

  /// Full-size row [y]'s coefficients: the area value at x is `ra[x] * v + rb[x]`,
  /// where v is the pixel's own value.
  void row(int y, Float32List ra, Float32List rb) {
    final fy = ((y + 0.5) / s - 0.5).clamp(0.0, lh - 1.0);
    final y0 = fy.floor(), y1 = math.min(lh - 1, y0 + 1);
    final dy = fy - y0;
    for (var x = 0; x < lw; x++) {
      _ra[x] = a[y0 * lw + x] * (1 - dy) + a[y1 * lw + x] * dy;
      _rb[x] = b[y0 * lw + x] * (1 - dy) + b[y1 * lw + x] * dy;
    }
    for (var x = 0; x < w; x++) {
      final d = dx[x];
      ra[x] = _ra[x0[x]] * (1 - d) + _ra[x1[x]] * d;
      rb[x] = _rb[x0[x]] * (1 - d) + _rb[x1[x]] * d;
    }
  }
}

/// Mean over a (2r+1)² window, edges repeated: two running-sum passes.
Float32List _box(Float32List src, int w, int h, int r) {
  final tmp = Float32List(w * h), out = Float32List(w * h);
  final k = 2 * r + 1;
  for (var y = 0; y < h; y++) {
    final row = y * w;
    var sum = 0.0;
    for (var d = -r; d <= r; d++) {
      sum += src[row + d.clamp(0, w - 1)];
    }
    for (var x = 0; x < w; x++) {
      tmp[row + x] = sum / k;
      sum += src[row + (x + r + 1).clamp(0, w - 1)] - src[row + (x - r).clamp(0, w - 1)];
    }
  }
  for (var x = 0; x < w; x++) {
    var sum = 0.0;
    for (var d = -r; d <= r; d++) {
      sum += tmp[d.clamp(0, h - 1) * w + x];
    }
    for (var y = 0; y < h; y++) {
      out[y * w + x] = sum / k;
      sum += tmp[(y + r + 1).clamp(0, h - 1) * w + x] - tmp[(y - r).clamp(0, h - 1) * w + x];
    }
  }
  return out;
}
