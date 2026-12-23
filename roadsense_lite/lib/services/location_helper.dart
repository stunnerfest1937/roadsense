import 'package:geolocator/geolocator.dart';

/// Checks GPS is on and location permission is granted (asks if needed).
/// Returns an error message to show the user, or null when all is fine.
Future<String?> ensureLocationReady() async {
  if (!await Geolocator.isLocationServiceEnabled()) {
    await Geolocator.openLocationSettings();
    return 'Turn on Location (GPS) in the phone settings, then try again.';
  }
  var perm = await Geolocator.checkPermission();
  if (perm == LocationPermission.denied) {
    perm = await Geolocator.requestPermission();
  }
  if (perm == LocationPermission.deniedForever) {
    await Geolocator.openAppSettings();
    return 'Location is blocked for this app. Allow it in App settings → Permissions → Location.';
  }
  if (perm == LocationPermission.denied) {
    return 'Location permission is required.';
  }
  return null;
}

/// Best effort "where am I right now":
/// a fresh fix if one arrives within [timeout], otherwise the phone's last known
/// position (usually only seconds or minutes old), otherwise null.
Future<Position?> currentPosition({Duration timeout = const Duration(seconds: 10)}) async {
  try {
    return await Geolocator.getCurrentPosition(
      locationSettings: LocationSettings(
        accuracy: LocationAccuracy.high,
        timeLimit: timeout,
      ),
    );
  } catch (_) {
    try {
      return await Geolocator.getLastKnownPosition();
    } catch (_) {
      return null;
    }
  }
}
