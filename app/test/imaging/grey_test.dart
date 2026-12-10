// A greyscale panel (the E1003's 16 greys): photos are processed as lightness only.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_frame/features/prepare/photo_editor.dart';
import 'package:ink_frame/imaging/auto.dart';
import 'package:ink_frame/imaging/color_space.dart';
import 'package:ink_frame/imaging/od_pipeline.dart';
import 'package:ink_frame/imaging/palette.dart';
import 'package:ink_frame/imaging/pipeline.dart';
import 'package:ink_frame/imaging/tone.dart' show lstarOf, luminanceOfLstar;
import 'package:ink_frame/l10n/app_localizations.dart';

import 'pipeline_test.dart' show photo, spectra6;

Palette presetPalette(String id) {
  final presets = jsonDecode(File('../shared/presets.json').readAsStringSync()) as Map<String, dynamic>;
  return Palette.fromJson((presets['palettes'] as List).cast<Map<String, dynamic>>().firstWhere((p) => p['id'] == id));
}

Uint8List flat(int w, int h, List<int> rgb) {
  final out = Uint8List(w * h * 4);
  for (var i = 0; i < out.length; i += 4) {
    out.setAll(i, [...rgb, 255]);
  }
  return out;
}

/// Mean luminance (linear) of the palette colours the dots use.
double meanLuminance(Uint8List indices, Palette p) {
  final y = [for (final c in p.colors) 0.2126729 * srgbToLinear(c[0]) + 0.7151522 * srgbToLinear(c[1]) + 0.0721750 * srgbToLinear(c[2])];
  var sum = 0.0;
  for (final i in indices) {
    sum += y[i];
  }
  return sum / indices.length;
}

void main() {
  final gray16 = presetPalette('gray16');

  test('the E1003 palette is grey, Spectra 6 is not', () {
    expect(gray16.length, 16);
    expect(gray16.isGrey, isTrue);
    expect(presetPalette('spectra6').isGrey, isFalse);
    expect(spectra6.isGrey, isFalse);
  });

  test('a saturated colour comes out like the grey of the same luminance', () {
    // sRGB red 255,0,0 has luminance 0.2126729 → sRGB grey 127.
    final y = 0.2126729;
    final g = linearToSrgb(y);
    for (final pattern in DotPattern.values) {
      PhotoJob job(List<int> rgb) => PhotoJob(
            rgba: flat(64, 48, rgb),
            width: 64,
            height: 48,
            outWidth: 64,
            outHeight: 48,
            palette: gray16,
            adjustments: PhotoAdjustments(automatic: false, pattern: pattern),
          );
      final (red, _) = ditherPhoto(job([255, 0, 0]), random: math.Random(1).nextDouble);
      final (grey, _) = ditherPhoto(job([g, g, g]), random: math.Random(1).nextDouble);
      expect(red, grey, reason: pattern.name);
    }
  });

  test('a smooth ramp uses every grey and keeps its lightness', () {
    const w = 256, h = 32;
    final ramp = Uint8List(w * h * 4);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        ramp.setAll((y * w + x) * 4, [x, x, x, 255]);
      }
    }
    final idx = runPipeline(ramp, w, h, gray16, faithful);
    expect(idx.toSet().length, 16);
    // Left to right, the dots get lighter: compare the mean luminance of 8 bands.
    var last = -1.0;
    for (var b = 0; b < 8; b++) {
      final band = Uint8List.fromList([
        for (var y = 0; y < h; y++)
          for (var x = b * 32; x < (b + 1) * 32; x++) idx[y * w + x],
      ]);
      final m = meanLuminance(band, gray16);
      expect(m, greaterThan(last));
      last = m;
    }
  });

  test('flat mid grey: the dots average to the mapped grey', () {
    // Faithful mapping: source 0–1 linear → the panel's black–white, so linear 0.5
    // lands halfway between the black's and the white's luminance.
    final v = linearToSrgb(0.5);
    final idx = runPipeline(flat(200, 100, [v, v, v]), 200, 100, gray16, faithful);
    final yb = srgbToLinear(gray16.colors.first[0]), yw = srgbToLinear(gray16.colors.last[0]);
    expect(meanLuminance(idx, gray16), closeTo(yb + 0.5 * (yw - yb), 0.005));
  });

  test('a grey panel starts from the lightness mapping, a colour one as before', () {
    expect(faithfulFor(gray16).rangeMapping, RangeMapping.lightness);
    expect(faithfulFor(spectra6), same(faithful));
  });

  test('lightness mapping: a mid grey lands halfway in L* between the panel black and white', () {
    final v = linearToSrgb(luminanceOfLstar(50));
    final idx = runPipeline(flat(200, 100, [v, v, v]), 200, 100, gray16, faithfulGrey);
    final yb = srgbToLinear(gray16.colors.first[0]), yw = srgbToLinear(gray16.colors.last[0]);
    final want = luminanceOfLstar((lstarOf(yb) + lstarOf(yw)) / 2);
    expect(meanLuminance(idx, gray16), closeTo(want, 0.005));
    // Brighter than the linear-light mapping would put it.
    expect(want, greaterThan(yb + srgbToLinear(v) * (yw - yb) + 0.02));
  });

  test('Automatic keeps the lightness mapping on a grey panel', () {
    final s = autoSettings(photo(240, 180), 240, 180, gray16);
    expect(s.rangeMapping, RangeMapping.lightness);
  });

  test('Automatic leaves colour alone on a grey panel', () {
    final rgba = photo(240, 180);
    expect(autoSettings(rgba, 240, 180, gray16).saturation, faithful.saturation);
  });

  testWidgets('Adjust has no Colour slider for a grey panel', (tester) async {
    Future<void> pump(bool showColour) => tester.pumpWidget(MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(
              child: AdjustControls(value: const PhotoAdjustments(), onChanged: (_) {}, showColour: showColour),
            ),
          ),
        ));
    await pump(true);
    expect(find.text('Colour'), findsOneWidget);
    await pump(false);
    expect(find.text('Colour'), findsNothing);
    expect(find.text('Brightness'), findsOneWidget);
    expect(find.text('Contrast'), findsOneWidget);
  });
}
