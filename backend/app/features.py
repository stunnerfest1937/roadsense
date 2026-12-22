"""Turn raw accelerometer readings into windows + statistical features.

Orientation-independent: we use the *magnitude* of the acceleration vector and
subtract its median (gravity), so it doesn't matter how the phone is mounted.
The magnitude gets a sign (see signed_magnitude) so that very hard down-swings
are not folded back.
"""
import math

import numpy as np

WINDOW_S = 2.0   # window length in seconds
STEP_S = 1.0     # slide step (50% overlap)
MIN_SAMPLES = 10
FEATURES = ["mean", "std", "ptp", "rms", "speed"]


GRAVITY_ALPHA = 0.02     # per sample: gravity direction follows in ~1 s at 50 Hz


def signed_magnitude(x, y, z):
    """Acceleration strength per sample, negative when it points against gravity.

    A plain magnitude can't go below 0: when a hit throws the phone down faster
    than falling (common on two-wheelers), the reading folds back up and the
    shake of the strongest hits looks no bigger than ~2 g. The sign comes from a
    slow average of the readings (= which way is down), so phone angle, braking
    and turning still don't matter. Same steps as bump_detector.dart.
    """
    a, b = GRAVITY_ALPHA, 1.0 - GRAVITY_ALPHA
    out = []
    gx = gy = gz = None
    for xi, yi, zi in zip(x, y, z):
        if gx is None:
            gx, gy, gz = xi, yi, zi
        m = math.sqrt(xi * xi + yi * yi + zi * zi)
        out.append(-m if xi * gx + yi * gy + zi * gz < 0 else m)
        gx, gy, gz = a * xi + b * gx, a * yi + b * gy, a * zi + b * gz
    return np.array(out)


def dynamic_signal(x, y, z):
    m = signed_magnitude(x, y, z)
    return m - np.median(m)


def make_windows(t, x, y, z, lat, lon, speed, acc):
    """t in seconds (float array). Returns a list of window dicts."""
    t = np.asarray(t, dtype=float)
    if len(t) < MIN_SAMPLES:
        return []
    sig = dynamic_signal(*(np.asarray(a, dtype=float).tolist() for a in (x, y, z)))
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
