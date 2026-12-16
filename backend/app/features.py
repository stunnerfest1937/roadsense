"""Turn raw accelerometer readings into windows + statistical features.

Orientation-independent: we use the *magnitude* of the acceleration vector and
subtract its median (gravity), so it doesn't matter how the phone is mounted.
"""
import numpy as np

WINDOW_S = 2.0   # window length in seconds
STEP_S = 1.0     # slide step (50% overlap)
MIN_SAMPLES = 10
FEATURES = ["mean", "std", "ptp", "rms", "speed"]


def dynamic_signal(x, y, z):
    m = np.sqrt(x ** 2 + y ** 2 + z ** 2)
    return m - np.median(m)


def make_windows(t, x, y, z, lat, lon, speed, acc):
    """t in seconds (float array). Returns a list of window dicts."""
    t = np.asarray(t, dtype=float)
    if len(t) < MIN_SAMPLES:
        return []
    sig = dynamic_signal(*(np.asarray(a, dtype=float) for a in (x, y, z)))
    lat, lon = np.asarray(lat, dtype=float), np.asarray(lon, dtype=float)
    speed, acc = np.asarray(speed, dtype=float), np.asarray(acc, dtype=float)
    out = []
    start = t[0]
    while start + WINDOW_S <= t[-1] + 1e-9:
        i0 = np.searchsorted(t, start)
        i1 = np.searchsorted(t, start + WINDOW_S)
        if i1 - i0 >= MIN_SAMPLES:
            w = sig[i0:i1]
            out.append({
                "t": float(start + WINDOW_S / 2),
                "mean": float(np.mean(w)),
                "std": float(np.std(w)),
                "ptp": float(np.ptp(w)),
                "rms": float(np.sqrt(np.mean(w ** 2))),
                "speed": float(np.mean(speed[i0:i1])),
                "lat": float(np.mean(lat[i0:i1])),
                "lon": float(np.mean(lon[i0:i1])),
                "acc": float(np.max(acc[i0:i1])),   # worst GPS accuracy in window (m)
            })
        start += STEP_S
    return out
