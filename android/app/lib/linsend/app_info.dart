import 'package:package_info_plus/package_info_plus.dart';

/// Runtime build metadata shared by the help/about card, settings footer and
/// diagnostic report. Defaults are only used if the platform channel fails.
class AppBuildInfo {
  static String version = '1.10.10';
  static String buildNumber = '28';

  static Future<void> load() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (info.version.isNotEmpty) version = info.version;
      if (info.buildNumber.isNotEmpty) buildNumber = info.buildNumber;
    } catch (_) {
      // Keep the compile-time fallback; about/diagnostics must still render.
    }
  }
}
