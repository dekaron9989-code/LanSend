import 'package:flutter/services.dart';

/// Android launcher shortcuts use the private `lanshare://shortcut/...` URI.
/// The native activity keeps the action until Dart asks for it, so cold starts
/// and resumes after a task relaunch are both covered.
class LsShortcuts {
  static const _channel = MethodChannel('com.lanshare.app/lanshare');

  static Future<String?> takeLaunchAction() async {
    try {
      return await _channel.invokeMethod<String>('getLaunchAction');
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }
}
