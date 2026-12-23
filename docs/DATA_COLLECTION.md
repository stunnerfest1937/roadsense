# Real-road data collection plan

The model can only be called "validated" after it is tested on drives it never saw.
The 47 windows from the first prototype were indoor phone movements and cannot be reused
(the features changed). Use this plan to collect real data in a few sessions.

## What to collect

| Item | Minimum | Why |
|---|---|---|
| Different routes | 3 (smooth, mixed, rough) | the model must see all three surfaces |
| Rides per route | 2 | one to train on, one to test on |
| Vehicles | 2 (e.g. car + scooter) | the detector is relative to each vehicle's normal shake |
| Phones / mounts | 2 | placement changes the signal |
| Speed | 20-50 km/h | below about 7 km/h nothing is analysed |

Each ride should be **at least 5 minutes**: the first ~20 s of driving only teach the vehicle's normal shake,
and the first and last 30 s are never uploaded (privacy).

## Before each ride

1. Server running and the app's **Profile -> Server** test shows green.
2. Phone fixed in a holder (not in a pocket or on a seat), screen may be off.
3. Battery set to **Unrestricted**, notifications and location allowed.
4. Turn on **Training mode** in the app so the label buttons appear.
5. One person drives, one person presses the labels. Never label while driving.

## During the ride

Press **Small bump** or **Strong impact** *right after* driving over a bump. Labels count if they are within
1 s of a reading, so press promptly. Do not press anything for smooth road: unlabelled time is "normal".
Write each ride in the log below, including bumps you could not label.

## After the ride

```bash
# find the journey ids and download each ride as labelled CSV
sqlite3 backend/roadsense.db "SELECT DISTINCT journey_id FROM readings;"
curl -o backend/data/ride1.csv http://localhost:8000/export/<journey_id>.csv

cd backend
python -m ml.train data/ride1.csv data/ride3.csv data/ride5.csv --test data/ride2.csv data/ride4.csv
```

Keep the `--test` rides completely separate: different rides, ideally a different route or vehicle.
Report the **per-class** precision and recall, not only accuracy: strong impacts are rare.
Compare against the built-in threshold rule by deleting `backend/model.joblib` and counting events on the same
test rides. If the model is not clearly better, say so in the report: that is an honest result.

## Ride log (copy per ride)

| Ride # | Date | Route | Vehicle | Phone + mount | Speed range | Labels pressed | Bumps missed | Weather | Notes |
|---|---|---|---|---|---|---|---|---|---|
| 1 | | | | | | | | | |

## Privacy

Data is anonymous (random journey id). If a rider wants their data removed, call
`DELETE /journeys/<journey_id>` on the server; the road scores update immediately.
