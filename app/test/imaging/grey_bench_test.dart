// The E1003's 16 greys at 1872×1404 on real photos (not part of the normal run):
//   PHOTOS=<dir of .png/.jpg> [OUT=<dir>] flutter test test/imaging/grey_bench_test.dart
// Per photo: Automatic's search, each dot pattern's render with those settings (the
// quick lane), the upload PNG (Zopfli) and how close it is to the source.
@Tags(['bench'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:ink_frame/imaging/auto.dart';
import 'package:ink_frame/imaging/fidelity.dart';
import 'package:ink_frame/imaging/palette.dart';
import 'package:ink_frame/imaging/pipeline.dart';
import 'package:ink_frame/imaging/png_encoder.dart';

Palette presetPalette(String id) {
  final presets = jsonDecode(File('../shared/presets.json').readAsStringSync()) as Map<String, dynamic>;
  final p = (presets['palettes'] as List).cast<Map<String, dynamic>>().firstWhere((p) => p['id'] == id);
  return Palette.fromJson(p);
}

void main() {
  final dir = Platform.environment['PHOTOS'];
  if (dir == null) {
    test('grey bench', () {}, skip: 'Set PHOTOS to a directory of photos');
    return;
  }

  test('grey bench', () {
    const w = 1872, h = 1404;
    final palette = presetPalette('gray16');
    final out = Platform.environment['OUT'];
    final files = Directory(dir).listSync().whereType<File>().where((f) => RegExp(r'\.(png|jpe?g)$').hasMatch(f.path)).toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    // The same greys taken as a colour palette (one device colour off grey): what
    // the app did before it had a greyscale path. Scored on the same lightness target.
    final asColour = Palette(
        id: 'gray16-as-colour',
        names: palette.names,
        colors: palette.colors,
        deviceColors: [for (final c in palette.deviceColors) c == palette.deviceColors.last ? [c[0], c[1], c[2] - 1] : c]);
    final autoMs = <int>[];
    final before = <String, List<num>>{'ms': [], 'auto': [], 'bytes': [], 'score': []};
    final renderMs = <DotPattern, List<int>>{}, encodeMs = <DotPattern, List<int>>{};
    final bytes = <DotPattern, List<int>>{}, score = <DotPattern, List<double>>{};
    for (final f in files) {
      final src = img.decodeImage(f.readAsBytesSync())!.convert(numChannels: 4);
      final job = PhotoJob(
          rgba: src.getBytes(order: img.ChannelOrder.rgba),
          width: src.width,
          height: src.height,
          outWidth: w,
          outHeight: h,
          palette: palette);
      final sized = frameSized(job);
      final sw = Stopwatch()..start();
      final auto = autoSettings(sized, w, h, palette);
      autoMs.add(sw.elapsedMilliseconds);
      final fid = Fidelity(sized, w, h, palette);
      final name = f.uri.pathSegments.last.split('.').first;
      for (final pattern in DotPattern.values) {
        final j = PhotoJob(
            rgba: job.rgba,
            width: job.width,
            height: job.height,
            outWidth: w,
            outHeight: h,
            palette: palette,
            adjustments: PhotoAdjustments(pattern: pattern),
            autoSettings: auto);
        sw.reset();
        final (indices, _) = ditherPhoto(j, random: math.Random(1).nextDouble);
        (renderMs[pattern] ??= []).add(sw.elapsedMilliseconds);
        sw.reset();
        final png = PngEncoder.encode(indices, w, h, palette.deviceColors).bytes;
        (encodeMs[pattern] ??= []).add(sw.elapsedMilliseconds);
        (bytes[pattern] ??= []).add(png.length);
        (score[pattern] ??= []).add(fid.score(indices));
        if (out != null) {
          File('$out/${name}_${pattern.name}.png')
            ..createSync(recursive: true)
            ..writeAsBytesSync(png);
        }
      }
      {
        final j = PhotoJob(
            rgba: job.rgba, width: job.width, height: job.height, outWidth: w, outHeight: h, palette: asColour);
        sw.reset();
        final a = autoSettings(frameSized(j), w, h, asColour, maxPixels: (w ~/ 2) * (h ~/ 2));
        before['auto']!.add(sw.elapsedMilliseconds);
        sw.reset();
        final (indices, _) = ditherPhoto(PhotoJob(
            rgba: job.rgba, width: job.width, height: job.height, outWidth: w, outHeight: h, palette: asColour, autoSettings: a));
        before['ms']!.add(sw.elapsedMilliseconds);
        before['bytes']!.add(PngEncoder.encode(indices, w, h, palette.deviceColors).bytes.length);
        before['score']!.add(fid.score(indices));
      }
      // ignore: avoid_print
      print('$name: auto ${autoMs.last} ms, ${[for (final p in DotPattern.values) '${p.name} ${bytes[p]!.last ~/ 1024} KB'].join(', ')}');
    }
    double avg(List<num> v) => v.fold<double>(0, (a, b) => a + b) / v.length;
    // ignore: avoid_print
    print('\n== gray16 1872×1404, ${files.length} photos ==\n'
        'Automatic search: avg ${avg(autoMs).round()} ms, max ${autoMs.reduce(math.max)} ms\n'
        'pattern   render ms  encode ms   avg KB   max KB   ΔE×100 (vs lightness)');
    for (final p in DotPattern.values) {
      // ignore: avoid_print
      print('${p.name.padRight(8)} ${avg(renderMs[p]!).round().toString().padLeft(9)} ${avg(encodeMs[p]!).round().toString().padLeft(10)} '
          '${(avg(bytes[p]!) / 1024).toStringAsFixed(0).padLeft(8)} ${(bytes[p]!.reduce(math.max) / 1024).toStringAsFixed(0).padLeft(8)} '
          '${avg(score[p]!).toStringAsFixed(2).padLeft(8)}');
    }
    // ignore: avoid_print
    print('before: Automatic (colour path, half size) ${avg(before['auto']!).round()} ms; fine render '
        '${avg(before['ms']!).round()} ms, ${(avg(before['bytes']!) / 1024).toStringAsFixed(0)} KB avg, '
        '${(before['bytes']!.reduce(math.max) / 1024).toStringAsFixed(0)} KB max, ΔE×100 ${avg(before['score']!).toStringAsFixed(2)}');
  }, timeout: const Timeout(Duration(minutes: 90)));
}
