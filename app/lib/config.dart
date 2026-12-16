// Change this to your deployed backend URL (e.g. https://roadsense-xyz.onrender.com).
// Testing on a real phone against your laptop: use your laptop's Wi-Fi IP,
// e.g. http://192.168.1.23:8000  (phone and laptop on the same Wi-Fi).
const String kBaseUrl = 'http://192.168.1.23:8000';

// Accelerometer sampling: 50 Hz is plenty for road bumps.
const int kSamplePeriodMs = 20;

// Privacy: drop this many seconds from the start and end of every trip
// before uploading (hides home/work).
const int kTrimSeconds = 30;

// Upload this many readings per request (~100 s at 50 Hz).
const int kUploadChunk = 5000;
