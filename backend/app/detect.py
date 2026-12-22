"""Sort the shocks of a journey into small bumps and strong impacts, for any vehicle.

Shake = peak-to-peak of the acceleration magnitude in a 2 s window (features.py).
A fixed cut-off does not work across vehicles: a scooter's handlebar shakes more
on a smooth road than a car does over a speed breaker. So every window is
compared with the *normal shake of this journey* (its "floor"):

    floor          the 25th percentile of the last FLOOR_WINDOWS driving windows
                   (~3 min), never below FLOOR_MIN
    small bump     shake >= SMALL_RATIO  x floor   (default 2.5x)
    strong impact  shake >= STRONG_RATIO x floor   (default 6x)

With FLOOR_MIN = 1.0 m/s^2 a smooth car ride gets the old fixed rule
(2.5 / 6.0 m/s^2); shakier vehicles and phone mounts get proportionally higher
cut-offs. The first FLOOR_WARMUP driving windows only teach the floor; they are
classified as soon as it is known, so bumps early in a trip are not lost.

The phone runs the same rule live (roadsense_lite/lib/services/bump_detector.dart).
Keep the two in step: tests/test_detect.py and test/bump_detector_test.dart feed
the same synthetic ride and expect the same events.

A trained model (backend/model.joblib, made by ml/train.py) replaces the ratio
rule if the file exists. Settings can be tuned with environment variables; when
they change, stored journeys are analysed again (see analysis.py).
"""
import os
from collections import deque
from pathlib import Path

from .features import FEATURES, STEP_S

SMALL_RATIO = float(os.getenv("SMALL_RATIO", "2.5"))   # x normal shake
STRONG_RATIO = float(os.getenv("STRONG_RATIO", "6.0"))  # x normal shake
FLOOR_MIN = float(os.getenv("FLOOR_MIN", "1.0"))        # m/s^2
FLOOR_WARMUP = 20        # driving windows (~20 s) before the floor is trusted
FLOOR_WINDOWS = 180      # driving windows (~3 min) the floor is taken from
FLOOR_PERCENTILE = 0.25
MIN_SPEED = float(os.getenv("MIN_SPEED", "2.0"))        # m/s (~7 km/h): ignore slower
MAX_GPS_ERR = float(os.getenv("MAX_GPS_ERR", "30"))     # metres
MODEL_PATH = Path(__file__).resolve().parent.parent / "model.joblib"

_model = None
if MODEL_PATH.exists():
    import joblib
    _model = joblib.load(MODEL_PATH)

# Changes whenever detection would give different results, so stored journeys
# are analysed again (analysis.reanalyse_if_rule_changed).
RULE_VERSION = (f"ratio-2:{SMALL_RATIO}:{STRONG_RATIO}:{FLOOR_MIN}:{MIN_SPEED}:{MAX_GPS_ERR}:"
                + (f"model-{int(MODEL_PATH.stat().st_mtime)}" if _model is not None else "rule"))

LABELS = ("normal", "small_bump", "strong_impact")


def usable(w):
    return w["speed"] >= MIN_SPEED and w["acc"] <= MAX_GPS_ERR


def floor_of(shakes):
    """Normal shake: lower-quartile window shake, never below FLOOR_MIN."""
    if not shakes:
        return FLOOR_MIN
    s = sorted(shakes)
    return max(FLOOR_MIN, s[int(FLOOR_PERCENTILE * (len(s) - 1))])


class Detector:
    """Feed windows in time order; finish() returns the events."""

    def __init__(self, model=None):
        self.model = model
        self.recent = deque(maxlen=FLOOR_WINDOWS)  # shakes of recent driving windows
        self.pending = []      # windows (None = break) seen before the floor is known
        self.ready = False
        self.events = []
        self._run = None       # current bump: {"w": strongest window, "floor", "strong"}

    def feed(self, w):
        if not self.ready:
            self.pending.append(w)
            if usable(w):
                self.recent.append(w["ptp"])
                if len(self.recent) >= FLOOR_WARMUP:
                    self._replay(floor_of(self.recent))
            return
        self._step(w, floor_of(self.recent))
        if usable(w):
            self.recent.append(w["ptp"])

    def gap(self):
        """No data for a while (pause, GPS lost): a bump must not span it."""
        if self.ready:
            self._end_run()
        else:
            self.pending.append(None)

    def finish(self):
        if not self.ready:
            self._replay(floor_of(self.recent))  # short trip: best floor we have
        self._end_run()
        return self.events

    def _replay(self, floor):
        self.ready = True
        for w in self.pending:
            if w is None:
                self._end_run()
            else:
                self._step(w, floor)
        self.pending = []

    def _label(self, w, floor):
        if not usable(w):
            return "normal"
        if self.model is not None:
            return str(self.model.predict([[w[f] for f in FEATURES]])[0])
        ratio = w["ptp"] / floor
        if ratio >= STRONG_RATIO:
            return "strong_impact"
        if ratio >= SMALL_RATIO:
            return "small_bump"
        return "normal"

    def _step(self, w, floor):
        label = self._label(w, floor)
        if label == "normal":
            self._end_run()
            return
        # consecutive bumpy windows overlap: they are ONE bump, at its strongest window
        if self._run is None:
            self._run = {"w": w, "floor": floor, "strong": False}
        elif w["ptp"] > self._run["w"]["ptp"]:
            self._run["w"], self._run["floor"] = w, floor
        self._run["strong"] = self._run["strong"] or label == "strong_impact"

    def _end_run(self):
        if self._run is not None:
            w = self._run["w"]
            self.events.append({
                "t": w["t"], "lat": w["lat"], "lon": w["lon"],
                "label": "strong_impact" if self._run["strong"] else "small_bump",
                "ptp": w["ptp"], "floor": self._run["floor"],
            })
        self._run = None


def detect_events(windows):
    """All bumps in one journey's windows (time order)."""
    d = Detector(_model)
    prev_t = None
    for w in windows:
        if prev_t is not None and w["t"] - prev_t > STEP_S + 1e-6:
            d.gap()  # a missing window = a pause or lost GPS
        d.feed(w)
        prev_t = w["t"]
    return d.finish()
