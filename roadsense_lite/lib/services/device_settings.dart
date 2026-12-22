import 'package:flutter/services.dart';

/// Android settings that the location plugin does not cover (notifications,
/// battery optimisation), via a small channel in MainActivity.kt.
/// Every call fails soft: null / false when unavailable (tests, other platforms).
class DeviceSettings {
  DeviceSettings._();
  static const _channel = MethodChannel('roadsense/device');

  static Future<bool?> notificationsEnabled() => _call<bool>('notificationsEnabled');

  /// Shows Android's notification permission dialog when it still can.
  /// Returns false when it cannot (already decided): open the settings instead.
  static Future<bool> requestNotifications() async => (await _call<bool>('requestNotifications')) ?? false;

  static Future<void> openNotificationSettings() => _call<void>('openNotificationSettings');

  /// True when battery optimisation is off ("Unrestricted"), which keeps
  /// background recording alive on aggressive phones.
  static Future<bool?> batteryUnrestricted() => _call<bool>('batteryUnrestricted');

  static Future<void> openAppSettings() => _call<void>('openAppSettings');

  static Future<T?> _call<T>(String method) async {
    try {
      return await _channel.invokeMethod<T>(method);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }
}
