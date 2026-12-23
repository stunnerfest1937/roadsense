import 'package:flutter/material.dart';

import '../config.dart';
import 'local_db.dart';

/// User preferences, kept in the app's SQLite database (no extra package).
class AppSettings extends ChangeNotifier {
  AppSettings._();
  static final AppSettings instance = AppSettings._();

  bool onboardingDone = false;
  ThemeMode themeMode = ThemeMode.light;
  String displayName = '';
  String serverUrl = kBaseUrl;
  DateTime? lastUploadAt;

  /// Shows the "Small bump / Strong impact" buttons while recording, to label
  /// bumps by hand for training a model. Off: bumps are only sorted automatically.
  bool trainingMode = false;

  /// Base URL of the RoadSense backend (Profile → Server address).
  String get baseUrl => serverUrl;

  Future<void> load() async {
    try {
      final s = await LocalDb.instance.allSettings();
      onboardingDone = s['onboarding_done'] == '1';
      themeMode = switch (s['theme']) {
        'dark' => ThemeMode.dark,
        'system' => ThemeMode.system,
        _ => ThemeMode.light,
      };
      displayName = s['display_name'] ?? '';
      trainingMode = s['training_mode'] == '1';
      final url = s['server_url'];
      if (url != null && url.isNotEmpty) serverUrl = url;
      final last = int.tryParse(s['last_upload'] ?? '');
      lastUploadAt = last == null ? null : DateTime.fromMillisecondsSinceEpoch(last);
    } catch (_) {
      // first launch problems must never block the app: defaults are fine
    }
    notifyListeners();
  }

  Future<void> setOnboardingDone(bool done) async {
    onboardingDone = done;
    notifyListeners();
    await LocalDb.instance.putSetting('onboarding_done', done ? '1' : '0');
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    themeMode = mode;
    notifyListeners();
    await LocalDb.instance.putSetting('theme', switch (mode) {
      ThemeMode.dark => 'dark',
      ThemeMode.system => 'system',
      ThemeMode.light => 'light',
    });
  }

  Future<void> setTrainingMode(bool on) async {
    trainingMode = on;
    notifyListeners();
    await LocalDb.instance.putSetting('training_mode', on ? '1' : '0');
  }

  Future<void> setDisplayName(String name) async {
    displayName = name.trim();
    notifyListeners();
    await LocalDb.instance.putSetting('display_name', displayName);
  }

  /// Accepts "192.168.1.36:8000" or a full URL; returns the stored value.
  static String normalizeUrl(String input) {
    var url = input.trim();
    if (url.isEmpty) return kBaseUrl;
    if (!url.startsWith('http://') && !url.startsWith('https://')) url = 'http://$url';
    while (url.endsWith('/')) {
      url = url.substring(0, url.length - 1);
    }
    return url;
  }

  Future<void> setServerUrl(String url) async {
    serverUrl = normalizeUrl(url);
    notifyListeners();
    await LocalDb.instance.putSetting('server_url', serverUrl == kBaseUrl ? null : serverUrl);
  }

  Future<void> markUploaded(DateTime t) async {
    lastUploadAt = t;
    notifyListeners();
    await LocalDb.instance.putSetting('last_upload', '${t.millisecondsSinceEpoch}');
  }
}
