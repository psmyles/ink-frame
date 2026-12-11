// Greyscale panels' tone (grey_tone.dart): Automatic's look after the user's GreyCard
// edits, and the sliders under More options.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_frame/features/prepare/photo_editor.dart';
import 'package:ink_frame/imaging/auto.dart';
import 'package:ink_frame/imaging/color_space.dart';
import 'package:ink_frame/imaging/grey_tone.dart';
import 'package:ink_frame/imaging/od_pipeline.dart';
import 'package:ink_frame/imaging/pipeline.dart';
import 'package:ink_frame/imaging/tone.dart' show lstarOf, luminanceOfLstar;
import 'package:ink_frame/l10n/app_localizations.dart';

import 'grey_test.dart' show flat, meanLuminance, presetPalette;
import 'pipeline_test.dart' show photo, spectra6;

/// sRGB grey of lightness [l] (L*).
int greyOf(double l) => linearToSrgb(luminanceOfLstar(l));

double lOf(int v) => lstarOf(srgbToLinear(v));

/// A left-to-right ramp in L* from [from] to [to], with fine vertical stripes of
/// ±[texture] L* on top (detail to keep or sharpen).
Uint8List ramp(int w, int h, double from, double to, {double texture = 0}) {
  final out = Uint8List(w * h * 4);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final l = from + (to - from) * x / (w - 1) + (x % 4 < 2 ? texture : -texture);
      final v = greyOf(l.clamp(0, 100).toDouble());
      out.setAll((y * w + x) * 4, [v, v, v, 255]);
    }
  }
  return out;
}

/// Mean L* of the grey image after [tone], over columns [x0, x1).
double meanL(Uint8List rgba, int w, int h, [int x0 = 0, int? x1]) {
  x1 ??= w;
  var sum = 0.0;
  for (var y = 0; y < h; y++) {
    for (var x = x0; x < x1; x++) {
      sum += lOf(rgba[(y * w + x) * 4]);
    }
  }
  return sum / (h * (x1 - x0));
}

Uint8List toned(Uint8List rgba, int w, int h, GreyTone t) {
  final out = Uint8List.fromList(rgba);
  applyGreyTone(out, w, h, t);
  return out;
}

void main() {
  final gray16 = presetPalette('gray16');

  test('the neutral tone changes nothing, and is where Automatic-off starts', () {
    final p = photo(120, 90);
    expect(toned(p, 120, 90, GreyTone.neutral), p);
    expect(faithfulGrey.greyTone!.isNeutral, isTrue);
    expect(faithful.greyTone, isNull);
  });

  test('Automatic stretches a muted photo over the whole range', () {
    // L* 30–70: today's mapping puts it all on the middle greys.
    const w = 200, h = 40;
    final r = ramp(w, h, 30, 70);
    final t = autoGreyTone(r, w, h);
    expect(t.black, closeTo(0.9 * 30, 1));
    expect(t.white, closeTo(70 + 0.2 * 30, 1));
    final out = toned(r, w, h, t);
    // From L* 30–70 to about 7–87: black 90 % of the way to the darkest, white a
    // fifth of the way past the lightest towards 100.
    expect(meanL(out, w, h, 0, 4), lessThan(8));
    expect(meanL(out, w, h, w - 4), greaterThan(85));
    // On the frame: more of the 16 greys in use than before.
    final before = runPipeline(r, w, h, gray16, faithfulGrey).toSet().length;
    final after = runPipeline(r, w, h, gray16, faithfulGrey.copyWith(greyTone: t)).toSet().length;
    expect(before, lessThanOrEqualTo(10));
    expect(after, greaterThanOrEqualTo(14));
  });

  test('Automatic brightens a dark photo, never darkens a bright one', () {
    const w = 200, h = 20;
    final dark = autoGreyTone(ramp(w, h, 0, 60), w, h);
    expect(dark.midtones, lessThan(0.95));
    final bright = autoGreyTone(ramp(w, h, 30, 100), w, h);
    expect(bright.midtones, 1);
    // Very dark: lifted, but no further than the cap.
    final night = Uint8List.fromList([for (final v in ramp(w, h, 0, 100)) v ~/ 8]);
    expect(autoGreyTone(night, w, h).midtones, greaterThanOrEqualTo(0.6));
  });

  test('a flat photo is not blown up into noise', () {
    final t = autoGreyTone(flat(50, 50, [118, 118, 118]), 50, 50);
    expect(t.white - t.black, closeTo(40, 1e-9));
  });

  test('Detail sharpens: fine stripes get stronger, their surroundings keep their level', () {
    const w = 400, h = 20;
    final r = ramp(w, h, 40, 60, texture: 3);
    double stripes(Uint8List img) {
      var sum = 0.0;
      for (var x = 100; x < 300; x += 4) {
        sum += lOf(img[(10 * w + x) * 4]) - lOf(img[(10 * w + x + 2) * 4]);
      }
      return sum / 50;
    }

    final plain = toned(r, w, h, GreyTone.neutral), sharp = toned(r, w, h, const GreyTone(detail: 1.6));
    expect(stripes(plain), closeTo(6, 0.6));
    expect(stripes(sharp), greaterThan(stripes(plain) * 1.4));
    expect(meanL(sharp, w, h, 100, 300), closeTo(meanL(plain, w, h, 100, 300), 0.5));
  });

  test('Highlights and Shadows work on their own end of the range', () {
    const w = 300, h = 10;
    final r = ramp(w, h, 0, 100);
    final plain = toned(r, w, h, GreyTone.neutral);
    final up = toned(r, w, h, const GreyTone(shadows: GreyTone.maxArea));
    final down = toned(r, w, h, const GreyTone(highlights: -GreyTone.maxArea));
    double dark(Uint8List i) => meanL(i, w, h, 50, 100);
    double light(Uint8List i) => meanL(i, w, h, 200, 250);
    expect(dark(up) - dark(plain), greaterThan(8));
    expect(light(up) - light(plain), lessThan(dark(up) - dark(plain)));
    expect(light(plain) - light(down), greaterThan(8));
    expect(dark(plain) - dark(down), lessThan(light(plain) - light(down)));
    // At their strongest the ramp still rises (no reversed tones). Within a run of
    // equal 8-bit input the area value keeps moving, so a step may shift by one.
    for (final img in [up, down, toned(r, w, h, const GreyTone(shadows: -GreyTone.maxArea, highlights: GreyTone.maxArea))]) {
      for (var x = 1; x < w; x++) {
        expect(img[(5 * w + x) * 4], greaterThanOrEqualTo(img[(5 * w + x - 1) * 4] - 1));
        if (x >= 10) expect(img[(5 * w + x) * 4], greaterThan(img[(5 * w + x - 10) * 4]));
      }
    }
  });

  test("the frame's contrast: steep mid-tones, softer ends, nothing reversed", () {
    const w = 400, h = 4;
    final r = ramp(w, h, 0, 100);
    final plain = toned(r, w, h, GreyTone.neutral);
    final even = toned(r, w, h, const GreyTone(contrast: panelContrast));
    final soft = toned(r, w, h, const GreyTone(contrast: panelContrast, toe: panelToe, shoulder: panelShoulder));
    final lightOnly = toned(r, w, h, const GreyTone(contrast: panelContrast, shoulder: panelShoulder));
    double at(Uint8List img, int x) => lOf(img[x * 4]);
    // Mid-tones steeper: L* 40–60 spread over about twice the range (2.3 at mid grey).
    expect(at(soft, 240) - at(soft, 160), greaterThan(1.8 * (at(plain, 240) - at(plain, 160))));
    // Both ends keep more of their steps than with the same slope all the way.
    expect(at(soft, 380) - at(soft, 340), greaterThan(1.5 * (at(even, 380) - at(even, 340))));
    expect(at(soft, 360), lessThan(at(even, 360)));
    expect(at(soft, 60) - at(soft, 20), greaterThan(1.5 * (at(even, 60) - at(even, 20))));
    expect(at(soft, 40), greaterThan(at(even, 40)));
    // Each end is its own setting: the shoulder alone leaves the dark end as it was.
    expect(at(lightOnly, 40), closeTo(at(even, 40), 0.5));
    expect(at(lightOnly, 360), closeTo(at(soft, 360), 0.5));
    for (var x = 1; x < w; x++) {
      expect(soft[x * 4], greaterThanOrEqualTo(soft[(x - 1) * 4]));
    }
    // Automatic uses it.
    final t = autoGreyTone(r, w, h);
    expect([t.contrast, t.toe, t.shoulder], [panelContrast, panelToe, panelShoulder]);
  });

  test('every slider moves the photo the way its name says', () {
    const w = 200, h = 10;
    final r = ramp(w, h, 5, 95);
    final auto = autoGreyTone(r, w, h);
    double mean(PhotoAdjustments a) => meanL(toned(r, w, h, greyToneFor(a, auto)), w, h);
    double spread(PhotoAdjustments a) {
      final img = toned(r, w, h, greyToneFor(a, auto));
      return meanL(img, w, h, w - 40) - meanL(img, w, h, 0, 40);
    }

    final base = mean(const PhotoAdjustments());
    for (final a in [
      const PhotoAdjustments(brightness: 1),
      const PhotoAdjustments(whites: 1),
      const PhotoAdjustments(highlights: 1),
      const PhotoAdjustments(midtones: 1),
      const PhotoAdjustments(shadows: 1),
      const PhotoAdjustments(blacks: 1),
    ]) {
      expect(mean(a), greaterThan(base + 1), reason: '$a');
    }
    expect(mean(const PhotoAdjustments(brightness: -1)), lessThan(base - 1));
    expect(mean(const PhotoAdjustments(blacks: -1)), lessThan(base - 1));
    expect(spread(const PhotoAdjustments(contrast: 1)), greaterThan(spread(const PhotoAdjustments()) + 3));
    expect(spread(const PhotoAdjustments(contrast: -1)), lessThan(spread(const PhotoAdjustments()) - 3));
    expect(greyToneFor(const PhotoAdjustments(detail: -1), auto).detail, lessThan(auto.detail));
    // No slider moved: Automatic's own tone.
    final same = greyToneFor(const PhotoAdjustments(), auto);
    expect([same.black, same.white, same.midtones, same.contrast, same.detail, same.exposure],
        [auto.black, auto.white, auto.midtones, auto.contrast, auto.detail, auto.exposure]);
  });

  test('a grey panel: Automatic is the tone, with no search; a colour panel is as before', () {
    final p = photo(240, 180);
    final s = autoSettings(p, 240, 180, gray16);
    expect(s.greyTone, isNotNull);
    expect(s.greyTone!.isNeutral, isFalse);
    expect(s.rangeMapping, RangeMapping.lightness);
    expect([s.exposure, s.strength, s.shadowBoost], [1, 0, 0]);
    expect(autoSettings(p, 240, 180, spectra6).greyTone, isNull);
    // The grey sliders don't touch a colour panel's settings.
    final c = settingsFor(const PhotoAdjustments(whites: 1, highlights: 1, midtones: 1, shadows: 1, blacks: 1, detail: 1), faithful);
    final d = settingsFor(const PhotoAdjustments(), faithful);
    expect(c.greyTone, isNull);
    expect([c.exposure, c.strength, c.saturation, c.shadowBoost], [d.exposure, d.strength, d.saturation, d.shadowBoost]);
    // On a grey panel Brightness and Contrast move the tone, not the panel mapping.
    final g = settingsFor(const PhotoAdjustments(brightness: 1, contrast: 1), s);
    expect([g.exposure, g.strength], [s.exposure, s.strength]);
    expect(g.greyTone!.exposure, 1);
    expect(g.greyTone!.contrast, closeTo(panelContrast * math.pow(2, 0.7), 1e-9));
  });

  test('Automatic makes a muted photo darker in the shadows and lighter in the highlights on the frame', () {
    const w = 200, h = 40;
    final r = ramp(w, h, 25, 75);
    final job = PhotoJob(rgba: r, width: w, height: h, outWidth: w, outHeight: h, palette: gray16);
    final (plain, _) = ditherPhoto(PhotoJob(
        rgba: r, width: w, height: h, outWidth: w, outHeight: h, palette: gray16, adjustments: const PhotoAdjustments(automatic: false)));
    final (auto, _) = ditherPhoto(job);
    Uint8List cols(Uint8List idx, int x0, int x1) => Uint8List.fromList([
          for (var y = 0; y < h; y++)
            for (var x = x0; x < x1; x++) idx[y * w + x],
        ]);
    expect(meanLuminance(cols(auto, 0, 30), gray16), lessThan(meanLuminance(cols(plain, 0, 30), gray16)));
    expect(meanLuminance(cols(auto, w - 30, w), gray16), greaterThan(meanLuminance(cols(plain, w - 30, w), gray16)));
  });

  test('moving a grey slider counts as a change (Start over)', () {
    for (final a in [
      const PhotoAdjustments(whites: 0.1),
      const PhotoAdjustments(highlights: 0.1),
      const PhotoAdjustments(midtones: 0.1),
      const PhotoAdjustments(shadows: 0.1),
      const PhotoAdjustments(blacks: 0.1),
      const PhotoAdjustments(detail: 0.1),
    ]) {
      expect(a.isDefault, isFalse);
    }
    expect(const PhotoAdjustments().copyWith(shadows: 0.5).shadows, 0.5);
  });

  testWidgets('More options has the tone sliders on a grey panel only', (tester) async {
    PhotoAdjustments? changed;
    Future<void> pump(bool showColour) => tester.pumpWidget(MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(
              child: AdjustControls(value: const PhotoAdjustments(), onChanged: (a) => changed = a, showColour: showColour),
            ),
          ),
        ));
    const names = ['Whites', 'Highlights', 'Mid-tones', 'Shadows', 'Blacks', 'Detail'];
    await pump(false);
    expect(find.textContaining('full range of greys'), findsOneWidget);
    await tester.tap(find.text('More options'));
    await tester.pumpAndSettle();
    for (final n in names) {
      expect(find.text(n), findsOneWidget, reason: n);
    }
    expect(find.text('Dot pattern'), findsOneWidget);
    final shadows = find.byType(Slider).at(2 + 3); // after Brightness, Contrast, Whites, Highlights, Mid-tones
    await tester.ensureVisible(shadows);
    await tester.pumpAndSettle();
    await tester.drag(shadows, const Offset(80, 0));
    expect(changed!.shadows, greaterThan(0));

    await pump(true);
    await tester.pumpAndSettle();
    for (final n in names) {
      expect(find.text(n), findsNothing, reason: n);
    }
    expect(find.textContaining('full range of greys'), findsNothing);
  });
}
