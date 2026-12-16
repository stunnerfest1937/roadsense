"""Classify windows as normal / small_bump / strong_impact.

Uses a trained model (backend/model.joblib) if one exists, otherwise a simple
threshold rule on peak-to-peak vibration. Thresholds are tunable from your own
data (see ml/train.py output) via environment variables.
"""
import os
from pathlib import Path

from .features import FEATURES

SMALL_PTP = float(os.getenv("SMALL_PTP", "2.5"))     # m/s^2
STRONG_PTP = float(os.getenv("STRONG_PTP", "6.0"))   # m/s^2
MIN_SPEED = float(os.getenv("MIN_SPEED", "2.0"))     # m/s  (~7 km/h): ignore slower
MAX_GPS_ERR = float(os.getenv("MAX_GPS_ERR", "30"))  # metres
MODEL_PATH = Path(__file__).resolve().parent.parent / "model.joblib"

_model = None
if MODEL_PATH.exists():
    import joblib
    _model = joblib.load(MODEL_PATH)

LABELS = ("normal", "small_bump", "strong_impact")


def usable(w):
    return w["speed"] >= MIN_SPEED and w["acc"] <= MAX_GPS_ERR


def classify(w):
    if _model is not None:
        return str(_model.predict([[w[f] for f in FEATURES]])[0])
    if w["ptp"] >= STRONG_PTP:
        return "strong_impact"
    if w["ptp"] >= SMALL_PTP:
        return "small_bump"
    return "normal"


def detect_events(windows):
    """Classify usable windows, then merge runs of consecutive non-normal
    windows (they overlap) into ONE event so a bump isn't counted twice."""
    events, run = [], []

    def flush():
        if run:
            best = max(run, key=lambda r: r[0]["ptp"])
            label = "strong_impact" if any(l == "strong_impact" for _, l in run) else "small_bump"
            events.append({"t": best[0]["t"], "lat": best[0]["lat"], "lon": best[0]["lon"],
                           "label": label, "ptp": best[0]["ptp"]})
            run.clear()

    for w in windows:
        label = classify(w) if usable(w) else "normal"
        if label != "normal":
            run.append((w, label))
        else:
            flush()
    flush()
    return events
