"""Roads change: repaired potholes must fade, and a pothole only some drivers hit stays visible."""
import os

os.environ.setdefault("DB_PATH", ":memory:")

from app import cells as C
from tests.test_api import client, ride  # noqa: F401  (client is a fixture)

DAY = 86_400_000
T0 = 1_700_000_000_000
BOX = dict(min_lat=12.8, min_lon=77.5, max_lat=13.1, max_lon=77.7)


def upload(client, name, readings, days_later=0):
    for r in readings:
        r["t"] += days_later * DAY
    assert client.post("/upload", json={"batch_id": name, "journey_id": name, "readings": readings}).status_code == 200


def worst_cell(client):
    cells = [c for c in client.get("/cells", params=BOX).json() if c["strong"] > 0]
    assert cells
    return cells[0]


def test_weight_halves_every_half_life():
    assert C.weight(T0, T0) == 1.0
    assert abs(C.weight(T0, T0 + C.HALF_LIFE_DAYS * DAY) - 0.5) < 1e-9
    assert C.weight(None) == 1.0
    assert C.weight(T0 + DAY, T0) == 1.0          # clock skew: never above 1


def test_repaired_pothole_fades(client, monkeypatch):
    for i in range(4):                                   # 4 drivers hit the pothole
        upload(client, f"hit{i}", ride(spike_at=30, seed=i + 1))
    monkeypatch.setattr(C, "NOW_OVERRIDE", T0 + 100_000)
    assert worst_cell(client)["condition"] == "poor"

    for i in range(4):                                   # 90 days later it is repaired: 4 clean drives
        upload(client, f"clean{i}", ride(seed=10 + i), days_later=90)
    monkeypatch.setattr(C, "NOW_OVERRIDE", T0 + 90 * DAY + 100_000)
    cell = worst_cell(client)
    assert cell["condition"] == "good", cell             # the old hits have faded
    assert cell["passes"] == 8 and cell["strong"] == 4   # raw history is kept

    monkeypatch.setattr(C, "HALF_LIFE_DAYS", 1e12)       # without decay it would still be flagged
    old = worst_cell(client)
    assert old["condition"] in ("fair", "poor") and old["bad_rate"] > 1.4          # about 1.5 (12 hit-points over 8 passes)


def test_pothole_only_some_drivers_hit_is_not_poor(client):
    upload(client, "hit", ride(spike_at=30, seed=1))
    for i in range(4):                                   # four drivers dodge it
        upload(client, f"dodge{i}", ride(seed=20 + i))
    cell = worst_cell(client)
    assert cell["condition"] == "fair" and cell["bad_rate"] == 0.6   # 3 / 5 passes


def test_only_old_data_is_insufficient(client, monkeypatch):
    for i in range(2):
        upload(client, f"old{i}", ride(spike_at=30, seed=i + 1))
    monkeypatch.setattr(C, "NOW_OVERRIDE", T0 + 120 * DAY)
    cells = client.get("/cells", params=BOX).json()
    assert cells and all(c["condition"] == "insufficient" for c in cells)
    assert max(c["age_days"] for c in cells) > 100
