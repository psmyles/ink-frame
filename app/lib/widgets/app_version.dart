import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../config/app_config.dart';
import '../l10n/app_localizations.dart';

/// pubspec.yaml's version (`1.0.0`), for a build without [AppConfig.buildTime].
final packageVersionProvider = FutureProvider<String>((ref) async => (await PackageInfo.fromPlatform()).version);

/// The installed app's version as people see it (Settings, Account): when it was built,
/// in this device's time zone and clock format ("Dec 11, 2026, 12:10 PM"), else
/// [packageVersion].
String appVersion(BuildContext context, String packageVersion, {String buildTime = AppConfig.buildTime}) {
  final built = DateTime.tryParse(buildTime);
  if (built == null) return packageVersion;
  final local = built.toLocal();
  final date = DateFormat.yMMMd(Localizations.localeOf(context).toString()).format(local);
  final time = MaterialLocalizations.of(context)
      .formatTimeOfDay(TimeOfDay.fromDateTime(local), alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context));
  return AppLocalizations.of(context).dateAndTime(date, time);
}
