"""Grid-cell road mapping (a simple stand-in for full map-matching).

The world is cut into squares of CELL_DEG degrees (~28 m). Every GPS point and
every event is assigned to a square. A road 'segment' = a cell.
"""
import math
import os
import time

CELL_DEG = 0.00025
MIN_PASSES = 2          # fewer journeys than this -> "insufficient"
FULL_CONFIDENCE = 5     # passes needed for confidence = 1.0

# Roads change (potholes get repaired or appear), so old journeys count less: an
# observation loses half its weight every HALF_LIFE_DAYS. A cell with less than
# MIN_EFFECTIVE "fresh-equivalent" passes is shown as insufficient (data too old).
HALF_LIFE_DAYS = float(os.getenv("HALF_LIFE_DAYS", "30"))
MIN_EFFECTIVE = 1.0
NOW_OVERRIDE = None     # epoch ms; tests set this so synthetic old journeys do not decay


def now_ms():
    return NOW_OVERRIDE if NOW_OVERRIDE is not None else int(time.time() * 1000)


def weight(last_t, now=None):
    """1.0 for a journey from now, 0.5 one half-life ago, ... (1.0 if its time is unknown)."""
    if last_t is None:
        return 1.0
    age_days = max(0.0, ((now_ms() if now is None else now) - last_t) / 86_400_000)
    return 0.5 ** (age_days / HALF_LIFE_DAYS)


def cell_of(lat, lon):
    # tiny epsilon: points exactly on a cell edge must not flip cells from float noise
    return f"{math.floor(lat / CELL_DEG + 1e-6)}_{math.floor(lon / CELL_DEG + 1e-6)}"


def cell_center(cell):
    i, j = (int(p) for p in cell.split("_"))
    return (i + 0.5) * CELL_DEG, (j + 0.5) * CELL_DEG


def score_cell(passes, small, strong, eff_passes=None, eff_bad=None):
    """Returns (condition, bad_rate, confidence).

    passes/small/strong are plain counts. eff_passes / eff_bad are the same numbers
    weighted by freshness (see weight()); without them nothing decays.
    """
    if eff_passes is None:
        eff_passes, eff_bad = passes, small + 3 * strong
    confidence = round(min(1.0, eff_passes / FULL_CONFIDENCE), 2)
    if passes < MIN_PASSES or eff_passes < MIN_EFFECTIVE:
        return "insufficient", None, confidence
    bad_rate = eff_bad / eff_passes              # strong impacts count triple
    if bad_rate < 0.5:
        return "good", round(bad_rate, 2), confidence
    if bad_rate < 1.5:
        return "fair", round(bad_rate, 2), confidence
    return "poor", round(bad_rate, 2), confidence


def densify(points, step_m=25.0):
    """Insert points so consecutive points are at most step_m apart."""
    if not points:
        return []
    out = [tuple(points[0])]
    for (la0, lo0), (la1, lo1) in zip(points, points[1:]):
        dy = (la1 - la0) * 111_320
        dx = (lo1 - lo0) * 111_320 * math.cos(math.radians((la0 + la1) / 2))
        n = max(1, int(math.hypot(dx, dy) // step_m))
        for k in range(1, n + 1):
            f = k / n
            out.append((la0 + (la1 - la0) * f, lo0 + (lo1 - lo0) * f))
    return out
