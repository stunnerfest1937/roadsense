"""Grid-cell road mapping (a simple stand-in for full map-matching).

The world is cut into squares of CELL_DEG degrees (~28 m). Every GPS point and
every event is assigned to a square. A road 'segment' = a cell.
"""
import math

CELL_DEG = 0.00025
MIN_PASSES = 2          # fewer journeys than this -> "insufficient"
FULL_CONFIDENCE = 5     # passes needed for confidence = 1.0


def cell_of(lat, lon):
    # tiny epsilon: points exactly on a cell edge must not flip cells from float noise
    return f"{math.floor(lat / CELL_DEG + 1e-6)}_{math.floor(lon / CELL_DEG + 1e-6)}"


def cell_center(cell):
    i, j = (int(p) for p in cell.split("_"))
    return (i + 0.5) * CELL_DEG, (j + 0.5) * CELL_DEG


def score_cell(passes, small, strong):
    """Returns (condition, bad_rate, confidence)."""
    if passes < MIN_PASSES:
        return "insufficient", None, round(passes / FULL_CONFIDENCE, 2)
    bad_rate = (small + 3 * strong) / passes     # strong impacts count triple
    confidence = round(min(1.0, passes / FULL_CONFIDENCE), 2)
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
