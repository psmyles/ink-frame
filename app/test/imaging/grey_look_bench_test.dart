// Grey panels' Automatic look against the user's own edits (not part of the normal
// run; PLAN.md §16 2026-12-11):
//   SOURCES=<dir> EXPORTS=<dir> [OUT=<dir>] flutter test test/imaging/grey_look_bench_test.dart
// For each photo in SOURCES with the same name in EXPORTS (the photo edited by hand,
// e.g. in GreyCard, same size): both cropped to the E1003 as the app does, then the
// mean L* error to the export of the photo as it is (the plain lightness mapping) and
// of Automatic's tone (its look, without the frame's contrast). OUT gets the frame's PNGs both ways (`<name>_before.png`,
// `<name>_after.png`) and a side-by-side preview of the panel's greys
// (`<name>_compare.png`: before | after | the export through the same mapping).
@Tags(['bench'])
library;

import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:ink_frame/imaging/auto.dart';
import 'package:ink_frame/imaging/color_space.dart';
import 'package:ink_frame/imaging/dither.dart' show preview;
import 'package:ink_frame/imaging/grey_tone.dart';
import 'package:ink_frame/imaging/pipeline.dart';
import 'package:ink_frame/imaging/png_encoder.dart';
import 'package:ink_frame/imaging/resize.dart';
import 'package:ink_frame/imaging/tone.dart' show lstarOf, toLuminance;

import 'grey_test.dart' show presetPalette;

Float64List lstar(Uint8List rgba) => Float64List.fromList([
      for (var i = 0; i < rgba.length; i += 4)
        lstarOf(0.2126729 * srgbToLinear(rgba[i]) + 0.7151522 * srgbToLinear(rgba[i + 1]) + 0.0721750 * srgbToLinear(rgba[i + 2])),
    ]);

double rmse(Float64List a, Float64List b) {
  var sum = 0.0;
  for (var i = 0; i < a.length; i++) {
    sum += (a[i] - b[i]) * (a[i] - b[i]);
  }
  return math.sqrt(sum / a.length);
}

void main() {
  final sources = Platform.environment['SOURCES'], exports = Platform.environment['EXPORTS'];
  if (sources == null || exports == null) {
    test('grey look bench', () {}, skip: 'Set SOURCES and EXPORTS to directories of photos');
    return;
  }

  test('grey look bench', () {
    const w = 1872, h = 1404, sw = 400, sh = 300;
    final palette = presetPalette('gray16');
    final out = Platform.environment['OUT'];
    final files = Directory(sources).listSync().whereType<File>().where((f) => RegExp(r'\.(png|jpe?g)$', caseSensitive: false).hasMatch(f.path)).toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    final before = <double>[], after = <double>[], autoMs = <int>[], renderMs = <int>[];
    for (final f in files) {
      final name = f.uri.pathSegments.last;
      final e = File('$exports/$name');
      if (!e.existsSync()) continue;
      PhotoJob job(File file, {PhotoAdjustments adjustments = const PhotoAdjustments(), GreyTone? tone}) {
        final im = img.decodeImage(file.readAsBytesSync())!.convert(numChannels: 4);
        return PhotoJob(
          rgba: im.getBytes(order: img.ChannelOrder.rgba),
          width: im.width,
          height: im.height,
          outWidth: w,
          outHeight: h,
          palette: palette,
          adjustments: adjustments,
          autoSettings: tone == null ? null : faithfulGrey.copyWith(greyTone: tone),
        );
      }

      final src = job(f), exp = job(e);
      final sized = frameSized(src), expSized = frameSized(exp);
      final watch = Stopwatch()..start();
      final auto = autoSettings(sized, w, h, palette);
      autoMs.add(watch.elapsedMilliseconds);

      // Lightness before the panel mapping, compared at 400×300.
      Float64List small(Uint8List rgba) => lstar(cropResize(rgba, w, h, CropRect(0, 0, w.toDouble(), h.toDouble()), sw, sh));
      final plain = Uint8List.fromList(sized);
      toLuminance(plain);
      final toned = Uint8List.fromList(plain);
      watch.reset();
      // The look as fitted to the exports: without the frame's contrast, which is
      // there to make the frame look like a monitor, not to match the photo in L*.
      applyGreyTone(toned, w, h, auto.greyTone!.copyWith(contrast: 1));
      renderMs.add(watch.elapsedMilliseconds);
      final target = small(expSized);
      before.add(rmse(small(plain), target));
      after.add(rmse(small(toned), target));
      // ignore: avoid_print
      print('$name: L* error ${before.last.toStringAsFixed(2)} → ${after.last.toStringAsFixed(2)}  ${auto.greyTone}');

      if (out != null) {
        final stem = name.split('.').first;
        final (a, _) = ditherPhoto(job(f, adjustments: const PhotoAdjustments(automatic: false)));
        final (b, _) = ditherPhoto(job(f, tone: auto.greyTone));
        final (c, _) = ditherPhoto(job(e, adjustments: const PhotoAdjustments(automatic: false)));
        File('$out/${stem}_before.png')
          ..createSync(recursive: true)
          ..writeAsBytesSync(PngEncoder.encode(a, w, h, palette.deviceColors, zopfli: 0).bytes);
        File('$out/${stem}_after.png').writeAsBytesSync(PngEncoder.encode(b, w, h, palette.deviceColors, zopfli: 0).bytes);
        // The panel's greys as the preview shows them, a third of the size, side by side.
        final sheet = img.Image(width: 3 * 624 + 20, height: 468);
        img.fill(sheet, color: img.ColorRgb8(255, 255, 255));
        for (final (k, idx) in [a, b, c].indexed) {
          final p = img.Image.fromBytes(width: w, height: h, bytes: preview(idx, palette).buffer, numChannels: 4);
          img.compositeImage(sheet, img.copyResize(p, width: 624, height: 468, interpolation: img.Interpolation.average), dstX: k * 634);
        }
        File('$out/${stem}_compare.png').writeAsBytesSync(img.encodePng(sheet));
      }
    }
    double avg(List<num> v) => v.fold<double>(0, (a, b) => a + b) / v.length;
    // ignore: avoid_print
    print('\n== ${before.length} photos: mean L* error to the exports: plain ${avg(before).toStringAsFixed(2)}, '
        'Automatic ${avg(after).toStringAsFixed(2)}; Automatic ${avg(autoMs).round()} ms, tone ${avg(renderMs).round()} ms per photo ==');
    expect(avg(after), lessThan(avg(before)));
  }, timeout: const Timeout(Duration(minutes: 30)));
}
