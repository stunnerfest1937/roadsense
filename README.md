# RoadSense Lite: starter code (Days 1-15 of the checklist)

```
backend/         FastAPI server: upload, bump detection, grid cells, route scoring, CSV export, training script
roadsense_lite/  Flutter Android app (ready to run): home dashboard, record, background tracking, SQLite, upload,
                 road map, route comparison, journey history, profile & settings
docs/            PROJECT_OVERVIEW.md: problem, aim, architecture, roadmap and limitations (for the report and viva)
                 DATA_COLLECTION.md: how to collect and label real drives and validate the model
render.yaml      one-click hosting blueprint (Docker, persistent disk) so the phone does not need your laptop
```

Status:
- **Backend is tested**: 30 automated tests pass (`python -m pytest -q`).
- **App is tested**: 30 tests pass (`flutter test`): route choice, bump detection, number formatting, and layout
  checks on a small phone (320 × 568) with large text in light and dark theme. `flutter analyze` reports no issues.
- **The app builds and runs on a real Android phone** (tested on a OnePlus) and reaches the backend over Wi-Fi.
- Background recording on a real drive still needs testing on your own phones.

## 0. What you need (one-time)

| Tool | Notes |
|---|---|
| Python 3.10+ | For the backend. |
| Flutter (stable, tested with 3.35) | `flutter doctor` should show a ✓ for Flutter. |
| **Android Studio** | Install it and finish the setup wizard. It installs the Android SDK, `adb` and Java, which Flutter needs to build for Android. Without it `flutter doctor` says *"Unable to locate Android SDK"* and the phone is never detected. |
| An Android phone + USB data cable | Some cables only charge. If the phone is never detected, try another cable. |

The first Android build downloads Gradle and several SDK parts automatically (10-15 minutes). Later builds take about a minute.

## 1. Run the backend (10 minutes)

```bash
cd backend
python3 -m venv .venv && source .venv/bin/activate      # Windows: .venv\Scripts\activate
pip install -r requirements.txt
python -m pytest -q                                       # should print: 31 passed
uvicorn app.main:app --host 0.0.0.0 --port 8000 --reload
```
Keep this terminal open. Open http://localhost:8000/docs to try every endpoint in the browser.

`--host 0.0.0.0` is required: it lets the phone reach the server over Wi-Fi. If the macOS firewall asks, allow incoming
connections for Python.

Data is kept in `backend/roadsense.db` (SQLite). That is fine for the project and for a laptop demo.
Free hosts (Render, Railway) wipe local files on restart, so for a hosted demo either use a host with a
persistent disk or use PostgreSQL (below).

### Use PostgreSQL instead of SQLite (optional)

Set `DATABASE_URL` before starting the server; without it the server uses the SQLite file as before.
To check which one uploads go to, open `/health`: it shows `"database":"postgresql"` or `"sqlite"`.

```bash
# 1. In PostgreSQL, once:  CREATE DATABASE roadsense;   (the server creates the tables itself)
export DATABASE_URL='postgresql://user:password@127.0.0.1:5432/roadsense'
# hosted PostgreSQL (Neon, Supabase, Render, ...): paste the connection string it gives you,
# which usually ends in ?sslmode=require
uvicorn app.main:app --host 0.0.0.0 --port 8000 --reload   # prints: Database: PostgreSQL 'roadsense' on ...
python -m app.copy_to_postgres   # optional, once: copies roadsense.db into PostgreSQL
```
Special characters in the password must be URL-encoded (`@` → `%40`, `:` → `%3A`, `/` → `%2F`).
To run the tests on PostgreSQL, give them an empty throwaway database (its tables are dropped before every test):
`TEST_DATABASE_URL='postgresql://user:password@127.0.0.1:5432/roadsense_test' python -m pytest -q`.

#### Supabase

In the Supabase dashboard press **Connect** and copy the connection string for where the server runs:

| Server runs on | Use | Looks like |
|---|---|---|
| Vercel | **Transaction pooler**, port 6543 | `postgresql://postgres.<project-ref>:<password>@<pooler-host>:6543/postgres?sslmode=require` |
| Laptop, Render | **Session pooler**, port 5432 | `postgresql://postgres.<project-ref>:<password>@<pooler-host>:5432/postgres?sslmode=require` |

The *direct* connection (`db.<project-ref>.supabase.co`) needs IPv6 unless you buy the IPv4 add-on, so avoid it.
Set the string as `DATABASE_URL` on the server only. It contains the database password: never put it in the app or in git.

On Vercel: project **Settings**: Root Directory `backend`, and `DATABASE_URL` under Environment Variables; then redeploy.

Supabase also offers tables through its own web API. RoadSense does not use it, so close it for these tables. After the
server has created them (open `/stats` once), run this in the Supabase **SQL Editor**:

```sql
ALTER TABLE batches       ENABLE ROW LEVEL SECURITY;
ALTER TABLE readings      ENABLE ROW LEVEL SECURITY;
ALTER TABLE marks         ENABLE ROW LEVEL SECURITY;
ALTER TABLE events        ENABLE ROW LEVEL SECURITY;
ALTER TABLE journey_cells ENABLE ROW LEVEL SECURITY;
ALTER TABLE journey_times ENABLE ROW LEVEL SECURITY;
ALTER TABLE meta          ENABLE ROW LEVEL SECURITY;
```
The server connects as `postgres`, the tables' owner, so it keeps working.

## 2. Point the app at your laptop

Find your laptop's Wi-Fi IP address:

```bash
ipconfig getifaddr en0        # macOS
ipconfig                      # Windows: look for "IPv4 Address"
```

Set it in `roadsense_lite/lib/config.dart`:

```dart
const String kDevBaseUrl = 'http://192.168.1.7:8000';            // your laptop's IP: debug builds (flutter run)
const String kProdBaseUrl = 'https://roadsense-436z.vercel.app'; // deployed backend: release builds
```

`flutter run` uses `kDevBaseUrl`; `flutter run --release`, `flutter build apk` and the APK from GitHub Actions use
`kProdBaseUrl`. To build against another server without editing the file, add
`--dart-define=API_BASE_URL=https://...` to the command.

For debug builds, the phone and the laptop must be on the **same Wi-Fi**. This is only the default: if your laptop's IP changes (new
network, router restart), change it in the app under **Profile → Server**, press **Test**, then **Save**. No rebuild
is needed.

## 3. Prepare the phone (one-time)

1. **Developer options:** go to Settings → About phone, then tap **Build number** 7 times.
   (OnePlus: Settings → About device → Version → Build number.)
2. In Developer options, turn on **USB debugging**. Also set **Default USB configuration → File transfer**
   and turn on **Stay awake**, so the phone doesn't fall back to "charging only" while you work.
3. Plug the phone in, unlock it, and tap **Allow** on the *"Allow USB debugging?"* pop-up
   (tick *Always allow from this computer*).
4. Check that the laptop sees it:
   ```bash
   flutter devices      # your phone should be listed
   ```

## 4. Build and run the app

```bash
cd roadsense_lite
flutter pub get          # if versions complain: flutter pub upgrade
flutter analyze          # should print: No issues found!
flutter run              # builds, installs and opens the app on the phone
```

The Android settings are already done in `roadsense_lite/android/`: permissions (internet, location, foreground service,
notifications, wake lock) and `usesCleartextTraffic="true"` (needed to call your laptop over http while testing).

The first launch shows a short introduction (once) and then asks for location. **Profile → Permissions** shows whether
location, notifications and battery are set up correctly; tap a row to fix it. The same settings in Android:
- Settings → Apps → RoadSense Lite → **Permissions → Location → Allow all the time**, with **Use precise location** on.
- Settings → Apps → RoadSense Lite → **Notifications → Allow**. This shows the "RoadSense Lite is recording" notification.
- Settings → Apps → RoadSense Lite → **Battery → Unrestricted**. Without this, the phone stops background recording.
- Xiaomi/Vivo/Oppo/Realme/OnePlus may also need **Autostart** turned on.

## 5. How to use it (matches the checklist)

The app has five tabs: **Home**, **Record**, **Road Map**, **Routes** and **Profile**. Journey history opens from
Home (*See all*) or Profile.

| Checklist day | What to do |
|---|---|
| 1-4 | Press **Start Journey** on Home or Record. The status shows *Finding GPS…*, then *Recording*, with a live map, speed, distance, readings and bump counts. Move the phone and check that the readings count goes up. **Pause** stops recording without ending the trip. Press **Stop**. |
| 5-9 | Ride with the screen locked. Bumps are sorted into small / strong automatically. For labelled training data, turn on **Profile → Training mode**: a passenger then taps "Small bump" / "Strong impact" right after bumps. Upload (Record tab, the sheet after Stop, or Profile). Export: open the journey in history and tap **Copy CSV export link**. |
| 10-11 | Save 5+ rides to `backend/data/`. Train: `python -m ml.train data/r1.csv data/r2.csv data/r3.csv --test data/r4.csv data/r5.csv` (run from `backend/`). Use the per-class table in your report. Until `model.joblib` exists the server uses the automatic rule below. |
| 12-13 | Upload 2+ rides over the same road, then open the **Road Map** tab. It opens at your current location (purple dot). Road segments turn green/yellow/red; fewer than 2 passes = grey (*Not enough data*, never "poor"). Tap a segment for its quality score, bumps, journey count, last update and confidence. |
| 14-15 | **Routes** tab: start typing a place (e.g. `VIT`, `Hinjaw`, `Pune Rail`, `Mumbai Airport`) and pick it from the suggestions, for both **From** and **To** (the ⌖ button uses your current location; ⇅ swaps them). Press **Compare routes**: up to 3 routes with distance, travel time, quality score and bumps, tagged **Shortest**, **Fastest**, **Smoothest** and **Recommended**. A route is only called smoothest when it has road data (2+ uploaded trips over it). Recommended = the smoothest route if it is at most 20% slower than the fastest, otherwise the fastest. **View on map** shows it full screen. |

**Journey ids:** the app shows only the first 8 characters. The CSV link copied from the journey screen has the full
id. From the laptop you can also list them all with:

```bash
cd backend
sqlite3 roadsense.db "SELECT DISTINCT journey_id FROM readings;"
```

**How bumps are sorted (no ML needed).** Every 2 s window gets a *shake* value (peak-to-peak of the acceleration
strength). A fixed cut-off can't work for every vehicle: a scooter's handlebar shakes more on a smooth road than a car
does over a speed breaker. So each window is compared with the journey's **normal shake** (the lower quartile of the
last ~3 minutes of driving, at least 1.0 m/s²): **2.5× normal = small bump, 6× normal = strong impact**. The first
~20 s of driving only teach the normal shake; bumps from that time are sorted as soon as it is known. The phone
(`bump_detector.dart`) and the server (`detect.py`) run the same rule, and tests check they give the same events.

Tune it from your own labelled rides with environment variables when starting the server, e.g.
`SMALL_RATIO=2 STRONG_RATIO=5 FLOOR_MIN=1.0 uvicorn app.main:app ...`. When the rule or its settings change, the server
analyses all stored journeys again on its first request (by hand: `python -m app.analysis`). `/events` reports each
bump's `severity` (how many times the normal shake), which helps pick the ratios.

## 6. Troubleshooting

| Problem | Fix |
|---|---|
| `flutter doctor`: *Unable to locate Android SDK* | Install Android Studio and finish its setup wizard. |
| Phone not listed in `flutter devices` | Unlock it, set the USB mode to **File transfer**, and accept the *Allow USB debugging* pop-up. Still missing: in Developer options tap **Revoke USB debugging authorisations**, turn USB debugging off and on, then replug. Try another cable or port. |
| Build fails with only a version number such as `25.0.4.1` | Gradle is too old for your Java version. The project already uses Gradle 9.1 + Android Gradle Plugin 8.13, which work with Android Studio's Java 25. Don't downgrade them. |
| Record screen stuck on *"Waiting for GPS fix…"* | GPS needs a view of the sky. Go outdoors or near a window. After 20 s the app tells you this too. |
| Road map shows the wrong city / no blue dot | Tap **My location** and check that location permission is *Allow* with *precise location* on. |
| Routes: *No places found* | Check the spelling or add the city (`Baner, Pune`). Press the keyboard's search key for a wider search. |
| Routes: *Cannot reach the RoadSense server* while searching | Place search goes through the backend, so the backend must be running and reachable (same fix as the next row). |
| Upload fails / map says *Could not load* | Open **Profile → Server** and press **Test**. Check that both devices are on the same Wi-Fi and that the server is running with `--host 0.0.0.0`. Open `http://<laptop-ip>:8000/health` in the phone's browser: it should show `{"ok":true,"database":"postgresql"}` (or `"sqlite"`). |
| Journeys show *Unknown area* | Place names are looked up through the backend after the trip. Make sure the server is reachable, then pull down to refresh the history. Very short trips (under about a minute) have no name because their ends are trimmed. |
| Red errors everywhere in VS Code (`Target of URI doesn't exist: package:flutter/...`) | Run `flutter pub get` inside `roadsense_lite/`. |

## 7. Known limits (say these in your report)

- Grid cells (~28 m) approximate road segments. A parallel road or flyover in the same cell shares a score.
- A cell needs 2+ separate journeys before it gets a colour; fewer = "Insufficient Data", never "Poor".
- Small / strong is relative to the vehicle's normal shake, so it works across vehicles and phone mounts, but speed
  still matters: the same speed breaker hits harder at 40 km/h than at 15 km/h. Speeds under ~7 km/h are ignored.
- On a long, continuously broken road the normal shake rises, so fewer single bumps stand out there.
- Readings are only stored once GPS has a fix, so the first seconds of a trip (or time indoors) are not recorded.
- Place search uses free OpenStreetMap services through the backend's `/places` endpoint: **Photon** for suggestions
  while typing, and **Nominatim** only when the user presses search and Photon found nothing (Nominatim's policy forbids
  search-as-you-type). The backend caches results for 24 h and spaces out requests (Nominatim max 1/second).
  Routing uses the public OSRM demo server, which often returns just 1 route. None of these promise uptime: for the
  demo, test your routes the day before.
- Background recording with the screen locked needs testing on each phone model. Battery savers can stop it.
- Map images are the standard OpenStreetMap tiles (no API key, but an internet connection is needed). Their usage
  policy is meant for light use such as this project; a public launch would need its own tile provider.
- Bump counts on the phone (Home, Record, history) come from the same rule as the server, run live. After upload the
  server analyses the journey again without its first and last 30 s (privacy) and possibly with a trained model, so
  its numbers can differ slightly.
  The road map always uses the server's numbers.

## API endpoints

| Endpoint | What it does |
|---|---|
| `GET /health` | `{"ok": true, "database": "postgresql"}` when the server is up. `"sqlite"` means `DATABASE_URL` is not set. |
| `POST /upload` | Sensor readings of one journey, in chunks. |
| `GET /cells?min_lat=…` | Road cells in a map area: condition, bad rate, passes, bumps, confidence and last update. The app turns the bad rate into the 0-100 quality score. |
| `GET /events?…` | Detected bumps in a map area. |
| `POST /route-score` | Road condition of a route (list of points). |
| `GET /export/{journey_id}.csv` | All readings of a journey as CSV. |
| `GET /journeys/{journey_id}` | Server analysis of one uploaded journey (readings, bumps, cells). |
| `GET /places?q=…` | Place suggestions (Photon; Nominatim on submit). |
| `GET /reverse?lat=…&lon=…` | Area name for a point (e.g. "Baner, Pune"), used for journey names. Area level only. |

## File map

- `backend/app/main.py`: API endpoints. `features.py`: windows + statistics. `detect.py`: small / strong rule
  (relative to the vehicle's normal shake) or trained model. `analysis.py`: whole-journey analysis after each upload.
  `cells.py`: grid cells, scoring. `db.py`: SQLite tables. `geocode.py`: place search for `/places` (Photon +
  Nominatim, cache, rate limits; settings via `PHOTON_URL`, `NOMINATIM_URL`, `GEOCODER_USER_AGENT`, `GEOCODER_COUNTRY`).
  `ml/train.py`: training. `tests/`: automated tests.
- `backend/app/geocode.py` also has `reverse_area` for `/reverse` (rounded to ~100 m, cached, area names only).
- `roadsense_lite/lib/main.dart`: app start (loads settings, theme, splash). `config.dart`: default server address,
  routing and map tile URLs, recording settings.
  - `core/`: design system. `theme.dart` (colours, spacing, light and dark theme), `road_quality.dart` (condition
    colours, labels, quality score), `format.dart` (distances, times, dates).
  - `services/`: everything that is not UI. `recorder.dart` (sensors + GPS + foreground notification, pause/resume,
    live distance and bumps), `bump_detector.dart` (on-phone version of the server's small / strong rule),
    `local_db.dart` (SQLite: readings, journeys, bump events, settings), `journey_store.dart` (journey list and
    totals), `uploader.dart` (chunked upload + trip-end trimming), `app_settings.dart` (theme, name, server address),
    `location_helper.dart` (permissions, "where am I"), `places_api.dart` (`/places`, `/reverse`), `route_api.dart`
    (OSRM routes + `/route-score`, picks shortest/fastest/smoothest/recommended), `road_api.dart` (`/cells`,
    `/journeys`, `/health`), `device_settings.dart` (notification and battery status from Android).
  - `screens/`: splash, onboarding, `home_shell.dart` (bottom navigation), home, record, road map, routes, history,
    journey detail, profile, and about/privacy/help (`info_screens.dart`). `journey_actions.dart` holds the
    start/stop journey flow shared by Home and Record.
  - `widgets/`: reusable parts. Buttons, cards, badges, map layers, logo, journey card, route card, road info sheet,
    place search field, animations.
  - `test/`: unit and widget tests.
- `roadsense_lite/android/`: Android project (permissions, Gradle 9.1, Android Gradle Plugin 8.13). `MainActivity.kt`
  reports notification and battery settings to the app; the launch screen is purple.


## Extra endpoints and hosting

- `GET /stats`: totals (journeys, readings, events, rated road cells, last upload) for a demo slide.
- `DELETE /journeys/{journey_id}`: removes one journey and its effect on road scores (privacy / "delete my data").
  In the app: open a journey, then **Delete from server**. **Profile -> Data & sync -> Community totals** shows `/stats`.
- **Hosting:** `backend/Dockerfile` builds a small server image (no scikit-learn). `render.yaml` deploys it on
  Render with a 1 GB disk mounted at `/data` (the database lives there via `DB_PATH`). Put the hosted URL in
  the app under **Profile -> Server**. A persistent disk needs a paid instance; the free tier resets the database.
  With a PostgreSQL database instead (set `DATABASE_URL` in Render's **Environment** tab), the disk is not needed:
  remove the `disk:` lines from `render.yaml` and the free tier keeps your data. On Vercel, which keeps no files
  between requests, `DATABASE_URL` is required (project **Settings -> Environment Variables**).
  A trained `model.joblib` is not included in the image; the server then uses the vehicle-relative rule.

## Install without USB (APK)

Every push builds an installable app in GitHub Actions. Open the repository -> **Actions** -> the latest run ->
**Artifacts** -> download `roadsense-lite-apk` (a zip containing `app-release.apk`). Send the APK to the phone
(Drive, WhatsApp, email), open it, and allow "Install unknown apps" when Android asks. Then set the server address
in **Profile -> Server**. The APK is signed with a debug key: fine for your project, not for the Play Store.

## How road scores age (repaired and dodged potholes)

- **Repairs:** every journey's observations lose half their weight every `HALF_LIFE_DAYS` (default 30, set by
  environment variable). A pothole hit by 4 drivers and then driven over cleanly 90 days later drops from "poor"
  to "good". The raw counts (`passes`, `small`, `strong`) are kept; the score uses `effective_passes` and
  `effective_bad`.
- **Old data only:** a cell whose observations are all old (less than 1 fresh-equivalent pass) is reported as
  `insufficient`, not as good or poor. `age_days` says how old the newest observation is.
- **Dodging:** the score is a rate (bumps per pass). If only 1 of 5 drivers hits a pothole it scores "fair"
  (3 / 5 = 0.6), not "poor". Swerving is sideways motion; the detector measures vertical shake only.
- Tests: `backend/tests/test_decay.py`.
