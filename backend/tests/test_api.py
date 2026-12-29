import math
import os
import random

os.environ["DB_PATH"] = ":memory:"  # replaced per-test below

import pytest
from fastapi.testclient import TestClient

from app import db as D


@pytest.fixture()
def client(tmp_path, monkeypatch):
    monkeypatch.setattr("app.db.DB_PATH", str(tmp_path / "t.db"))
    from app.main import app
    return TestClient(app)


def ride(spike_at=None, spike=12.0, seconds=60, hz=50, speed=10.0, seed=1):
    """Synthetic drive heading north at `speed` m/s; optional vertical jolt."""
    rnd = random.Random(seed)
    out = []
    for i in range(seconds * hz):
        t = i / hz
        z = 9.81 + rnd.gauss(0, 0.15)
        if spike_at is not None and spike_at <= t < spike_at + 0.2:
            z += spike * math.sin((t - spike_at) * 2 * math.pi * 5)
        out.append({"t": int(1_700_000_000_000 + t * 1000), "x": rnd.gauss(0, .1),
                    "y": rnd.gauss(0, .1), "z": z,
                    "lat": 12.9000 + speed * t / 111_320, "lon": 77.6000,
                    "speed": speed, "acc": 5})
    return out


def test_health(client):
    assert client.get("/health").json() == {"ok": True, "database": "postgresql" if D.DATABASE_URL else "sqlite"}


def test_strong_impact_detected_and_idempotent(client):
    body = {"batch_id": "b1", "journey_id": "j1", "readings": ride(spike_at=30)}
    r = client.post("/upload", json=body).json()
    assert r["status"] == "ok" and r["events"] == 1
    assert client.post("/upload", json=body).json()["status"] == "duplicate"
    ev = client.get("/events", params=dict(min_lat=12.8, min_lon=77.5, max_lat=13.1, max_lon=77.7)).json()
    assert len(ev) == 1 and ev[0]["label"] == "strong_impact"


def test_smooth_ride_has_no_events(client):
    r = client.post("/upload", json={"batch_id": "b", "journey_id": "j", "readings": ride()}).json()
    assert r["events"] == 0


def test_slow_speed_ignored(client):
    r = client.post("/upload", json={"batch_id": "b", "journey_id": "j",
                                     "readings": ride(spike_at=30, speed=0.5)}).json()
    assert r["events"] == 0


def test_cells_insufficient_then_poor_and_route_score(client):
    box = dict(min_lat=12.8, min_lon=77.5, max_lat=13.1, max_lon=77.7)
    client.post("/upload", json={"batch_id": "a", "journey_id": "j1", "readings": ride(spike_at=30, seed=1)})
    cells = client.get("/cells", params=box).json()
    assert cells and all(c["condition"] == "insufficient" for c in cells)  # one pass only

    client.post("/upload", json={"batch_id": "b", "journey_id": "j2", "readings": ride(spike_at=30, seed=2)})
    cells = client.get("/cells", params=box).json()
    assert any(c["condition"] == "poor" for c in cells)
    assert any(c["condition"] == "good" for c in cells)

    route = [[12.9000, 77.6000], [12.9054, 77.6000]]          # the road we drove
    s = client.post("/route-score", json={"points": route}).json()
    assert s["coverage"] > 0.6 and s["strong_impacts"] >= 2
    assert s["bad_rate"] is not None and s["bad_rate"] > 0
    other = [[12.9000, 77.6500], [12.9054, 77.6500]]          # nobody has driven here
    unknown = client.post("/route-score", json={"points": other}).json()
    assert unknown["condition"] == "insufficient" and unknown["bad_rate"] is None


def test_export_has_label_column(client):
    client.post("/upload", json={"batch_id": "a", "journey_id": "j1", "readings": ride(seconds=5),
                                 "marks": [{"t": 1_700_000_002_000, "label": "small_bump"}]})
    text = client.get("/export/j1.csv").text
    assert text.splitlines()[0].endswith("label") and "small_bump" in text


def test_cells_report_last_updated_and_journey_summary(client):
    r1 = ride(spike_at=30, seed=1)
    client.post("/upload", json={"batch_id": "a", "journey_id": "j1", "readings": r1})
    r2 = [dict(r, t=r["t"] + 86_400_000) for r in ride(spike_at=30, seed=2)]  # a day later
    client.post("/upload", json={"batch_id": "b", "journey_id": "j2", "readings": r2})
    cells = client.get("/cells", params=dict(min_lat=12.8, min_lon=77.5, max_lat=13.1, max_lon=77.7)).json()
    assert max(c["last_updated"] for c in cells) == r2[-1]["t"]

    s = client.get("/journeys/j1").json()
    assert s["readings"] == len(r1) and s["strong_impacts"] >= 1 and s["cells"] > 0
    assert client.get("/journeys/nope").status_code == 404


def test_bump_on_the_border_of_two_uploads_is_counted_once(client):
    rows = ride(spike_at=30)
    first, second = rows[:1505], rows[1505:]       # the border is in the middle of the bump
    client.post("/upload", json={"batch_id": "a", "journey_id": "j", "readings": first})
    r = client.post("/upload", json={"batch_id": "b", "journey_id": "j", "readings": second}).json()
    assert r["events"] == 1
    ev = client.get("/events", params=dict(min_lat=12.8, min_lon=77.5, max_lat=13.1, max_lon=77.7)).json()
    assert len(ev) == 1 and ev[0]["label"] == "strong_impact" and ev[0]["severity"] >= 6


def test_stored_journeys_are_analysed_again_when_the_rule_changes(client):
    client.post("/upload", json={"batch_id": "a", "journey_id": "j", "readings": ride(spike_at=30)})
    from app import db as D
    from app import main as M
    db = D.connect()
    db.execute("DELETE FROM events")                     # as if found by an older rule
    db.execute("UPDATE journey_cells SET small=0, strong=0")
    db.execute("UPDATE meta SET v='older-rule'")
    db.commit()
    M._checked_dbs.clear()                               # = server restarted
    s = client.get("/journeys/j").json()
    assert s["strong_impacts"] == 1


def test_stats_and_delete_journey(client):
    empty = client.get("/stats").json()
    assert empty["journeys"] == 0 and empty["readings"] == 0

    client.post("/upload", json={"batch_id": "a", "journey_id": "j1", "readings": ride(spike_at=30, seed=1)})
    client.post("/upload", json={"batch_id": "b", "journey_id": "j2", "readings": ride(spike_at=30, seed=2)})
    s = client.get("/stats").json()
    assert s["journeys"] == 2 and s["strong_impacts"] >= 2
    assert s["cells_rated"] > 0 and s["last_upload"] is not None

    r = client.delete("/journeys/j1").json()
    assert r["deleted"] == "j1" and r["readings"] > 0
    assert client.get("/journeys/j1").status_code == 404
    assert client.delete("/journeys/j1").status_code == 404
    after = client.get("/stats").json()
    assert after["journeys"] == 1
    # one journey left: every road cell is back to "insufficient"
    box = dict(min_lat=12.8, min_lon=77.5, max_lat=13.1, max_lon=77.7)
    assert all(c["condition"] == "insufficient" for c in client.get("/cells", params=box).json())
    assert after["cells_rated"] == 0
