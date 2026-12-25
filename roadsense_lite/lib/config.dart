import 'package:flutter/foundation.dart' show kReleaseMode;

// Backend address. Release builds (flutter run --release, flutter build apk,
// the APK from GitHub Actions) use the deployed backend on Vercel. Debug builds
// (flutter run) use your laptop: its Wi-Fi IP, phone and laptop on the same Wi-Fi.
// Either can be overridden when building: --dart-define=API_BASE_URL=https://...
// An address saved in the app under Profile -> Server still wins over this default.
const String kProdBaseUrl = 'https://roadsense-436z.vercel.app';
const String kDevBaseUrl = 'http://192.168.1.7:8000';
const String kBaseUrl = String.fromEnvironment('API_BASE_URL',
    defaultValue: kReleaseMode ? kProdBaseUrl : kDevBaseUrl);

// Accelerometer sampling: 50 Hz is plenty for road bumps.
const int kSamplePeriodMs = 20;

// Privacy: drop this many seconds from the start and end of every trip
// before uploading (hides home/work).
const int kTrimSeconds = 30;

// Upload this many readings per request (~100 s at 50 Hz).
const int kUploadChunk = 5000;

// --- Routes screen ---
// Place search goes through our backend (GET $kBaseUrl/places), which caches
// results and follows the free map services' usage rules. No API keys needed.
// Routing: public OSRM demo server (free, no uptime promise).
const String kOsrmBaseUrl = 'https://router.project-osrm.org';

// Wait this long after the last keystroke before searching (saves requests).
const int kPlaceSearchDebounceMs = 500;

// Start suggesting after this many characters.
const int kPlaceSearchMinChars = 2;

// --- Maps ---
// Standard OpenStreetMap tiles (free, no API key; usage policy:
// https://operations.osmfoundation.org/policies/tiles/). The app softens
// them with a colour filter (see widgets/map_parts.dart).
const String kMapTiles = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
const String kMapAttribution = '© OpenStreetMap contributors';

// Map start position before the user's location is known (Pune).
const double kDefaultLat = 18.5204;
const double kDefaultLon = 73.8567;

const String kAppVersion = '1.0.0';
