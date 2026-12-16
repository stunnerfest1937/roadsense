# RoadSense Lite: starter code (Days 1-13 of the checklist)

```
backend/   FastAPI server: upload, bump detection, grid cells, route scoring, CSV export, training script
app/       Flutter app code: record, background tracking, SQLite, upload, road map, route comparison
```

Status: **backend is tested** (6 automated tests pass). **The Flutter code has NOT been compiled or run**,
because there was no Flutter SDK where it was written. Expect to fix a few small errors (package versions, a renamed
parameter). Paste any error into Claude/ChatGPT with the file name and it is usually a one-line fix.

## 1. Run the backend (10 minutes)

```bash
cd backend
python -m venv .venv && source .venv/bin/activate      # Windows: .venv\Scripts\activate
pip install -r requirements.txt
python -m pytest -q                                      # should print: 6 passed
uvicorn app.main:app --host 0.0.0.0 --port 8000 --reload
```
Open http://localhost:8000/docs to try every endpoint in the browser.

Data is kept in `roadsense.db` (SQLite). That is fine for the project and for a laptop demo.
Free hosts (Render, Railway) wipe local files on restart, so for a hosted demo either use a host with a
persistent disk or switch `db.py` to Supabase/Neon Postgres later. Do not do this before the app works.

## 2. Create the Flutter app

Flutter only needs the code in `lib/` and `pubspec.yaml`. Create the Android scaffolding, then copy ours over it:

```bash
flutter create --platforms=android --org com.example roadsense_lite
# copy app/lib/* into roadsense_lite/lib/  and replace roadsense_lite/pubspec.yaml with app/pubspec.yaml
cd roadsense_lite
flutter pub get          # if versions complain: flutter pub upgrade
```

Edit `lib/config.dart` -> set `kBaseUrl` to your laptop's Wi-Fi IP, e.g. `http://192.168.1.23:8000`
(phone and laptop on the same Wi-Fi).

### Android settings (required)

In `android/app/src/main/AndroidManifest.xml`, inside `<manifest>` (above `<application>`):

```xml
<uses-permission android:name="android.permission.INTERNET"/>
<uses-permission android:name="android.permission.ACCESS_FINE_LOCATION"/>
<uses-permission android:name="android.permission.ACCESS_COARSE_LOCATION"/>
<uses-permission android:name="android.permission.FOREGROUND_SERVICE"/>
<uses-permission android:name="android.permission.FOREGROUND_SERVICE_LOCATION"/>
<uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>
<uses-permission android:name="android.permission.WAKE_LOCK"/>
```
and on the `<application ...>` tag add `android:usesCleartextTraffic="true"` (needed to call your laptop over http while testing).

In `android/app/build.gradle(.kts)` set `minSdk = 23`.

Run: plug in the phone (USB debugging on) -> `flutter run`.
On the phone: Settings -> Apps -> RoadSense Lite -> Battery -> **Unrestricted**, and allow notifications + location.
(Xiaomi/Vivo/Oppo/Realme also need "Autostart" on.)

## 3. How to use it (matches the checklist)

| Checklist day | What to do |
|---|---|
| 1-4 | Run the app, press Start, move the phone, Stop. Check readings count goes up. |
| 5-9 | Ride with screen locked. A passenger taps "Small bump" / "Strong impact" right after bumps. Upload. Export: `http://<server>:8000/export/<journey_id>.csv` (journey id = the 8 chars shown in the app; use the full id from `roadsense.db` or `/docs`). |
| 10-11 | Save 5+ rides to `backend/data/`. Train: `python -m ml.train data/r1.csv data/r2.csv data/r3.csv --test data/r4.csv data/r5.csv`. Use the per-class table in your report. Until `model.joblib` exists the server uses the threshold rule. |
| 12-13 | Upload 2+ rides over the same road, open the **Road map** tab: cells turn green/yellow/red; one pass = grey. |
| 14-15 | **Routes** tab: type two places on roads you rode. |

Tune detection without any ML: set `SMALL_PTP` / `STRONG_PTP` (m/s², defaults 2.5 / 6.0) when starting the server, e.g.
`SMALL_PTP=2 STRONG_PTP=5 uvicorn app.main:app ...`. Pick values from your own labelled rides.

## 4. Known limits (say these in your report)

- Grid cells (~28 m) approximate road segments. A parallel road or flyover in the same cell shares a score.
- A cell needs 2+ separate journeys before it gets a colour; fewer = "Insufficient Data", never "Poor".
- Bump size depends on speed, phone mount and vehicle. Speed is a model feature; speeds under ~7 km/h are ignored.
- Nominatim and the public OSRM server are free demo services: 1 request/second, no uptime promise. For the
  demo, test your routes the day before.
- Flutter code untested on real devices at the time of writing; background recording needs testing on your own phones.

## File map

- `backend/app/main.py`: API endpoints. `features.py`: windows + statistics. `detect.py`: threshold rule / model.
  `cells.py`: grid cells, scoring. `db.py`: SQLite tables. `ml/train.py`: training. `tests/`: automated tests.
- `app/lib/main.dart`: UI + consent. `recorder.dart`: sensors + GPS + foreground notification.
  `local_db.dart`: on-phone storage. `uploader.dart`: chunked upload + trip-end trimming.
  `map_screen.dart`: coloured cells. `route_screen.dart`: route comparison.
