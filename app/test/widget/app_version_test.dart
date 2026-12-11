// The app's version is when it was built, shown in this device's time zone and
// clock format (Settings, Account).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_frame/l10n/app_localizations.dart';
import 'package:ink_frame/widgets/app_version.dart';

Future<String> versionOn(WidgetTester tester, String buildTime, {bool use24Hour = false}) async {
  late String text;
  await tester.pumpWidget(MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: MediaQuery(
      data: MediaQueryData(alwaysUse24HourFormat: use24Hour),
      child: Builder(builder: (context) {
        text = appVersion(context, '1.0.0', buildTime: buildTime);
        return const SizedBox();
      }),
    ),
  ));
  return text;
}

void main() {
  // Built at 06:40 UTC: whatever that is here, the date and time move with it.
  final local = DateTime.utc(2026, 12, 11, 6, 40).toLocal();
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  final date = '${months[local.month - 1]} ${local.day}, ${local.year}';
  String two(int n) => n.toString().padLeft(2, '0');

  testWidgets('the build time in the local time zone, on a 12-hour clock', (tester) async {
    final h = local.hour % 12 == 0 ? 12 : local.hour % 12;
    expect(await versionOn(tester, '2026-12-11T06:40:00Z'), '$date, $h:${two(local.minute)} ${local.hour < 12 ? 'AM' : 'PM'}');
  });

  testWidgets('and on a 24-hour clock when the device uses one', (tester) async {
    expect(await versionOn(tester, '2026-12-11T06:40:00Z', use24Hour: true), '$date, ${two(local.hour)}:${two(local.minute)}');
  });

  testWidgets("a build without BUILD_TIME shows pubspec.yaml's version", (tester) async {
    expect(await versionOn(tester, ''), '1.0.0');
    expect(await versionOn(tester, 'not a time'), '1.0.0');
  });
}
