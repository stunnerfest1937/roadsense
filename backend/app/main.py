import csv
import io
from typing import List, Optional

from fastapi import FastAPI, HTTPException, Query
from fastapi.responses import PlainTextResponse
from pydantic import BaseModel, Field

from . import cells as C
from . import db as D
from . import geocode as G
from .analysis import analyse_journey, reanalyse_if_rule_changed
from .db import connect as _connect
from .detect import MAX_GPS_ERR

app = FastAPI(title="RoadSense Lite API")

_checked_dbs = set()


def connect():
    """Database connection; the first time per database, journeys stored
    with an older bump-detection rule are analysed again."""
    db = _connect()
    if D.target() not in _checked_dbs:
        reanalyse_if_rule_changed(db)
        _checked_dbs.add(D.target())
    return db


class Reading(BaseModel):
    t: int                      # epoch milliseconds
    x: float
    y: float
    z: float
    lat: float
    lon: float
    speed: float = 0.0          # m/s
    acc: float = 5.0            # GPS accuracy, metres


class Mark(BaseModel):
    t: int
    label: str                  # normal | small_bump | strong_impact


class Upload(BaseModel):
    batch_id: str               # unique per batch -> safe to retry
    journey_id: str             # random anonymous id, NOT a phone/user id
    readings: List[Reading] = Field(max_length=200_000)
    marks: List[Mark] = []


class RouteBody(BaseModel):
    points: List[List[float]]   # [[lat, lon], ...] from the routing service


@app.get("/health")
def health():
    """Also names the database uploads go to, so a forgotten DATABASE_URL is easy to spot."""
    return {"ok": True, "database": "postgresql" if D.DATABASE_URL else "sqlite"}


@app.post("/upload")
def upload(body: Upload):
    db = connect()
    if db.execute("SELECT 1 FROM batches WHERE batch_id=?", (body.batch_id,)).fetchone():
        return {"status": "duplicate", "events": 0}

    rs = sorted(body.readings, key=lambda r: r.t)
    db.executemany(
        "INSERT INTO readings VALUES (?,?,?,?,?,?,?,?,?)",
        [(body.journey_id, r.t, r.x, r.y, r.z, r.lat, r.lon, r.speed, r.acc) for r in rs])
    db.executemany("INSERT INTO marks VALUES (?,?,?)",
                   [(body.journey_id, m.t, m.label) for m in body.marks])

    # 1. every cell this journey drove through counts as one "pass"
    visited = {C.cell_of(r.lat, r.lon) for r in rs
               if r.acc <= MAX_GPS_ERR and (r.lat or r.lon)}
    for cell in visited:
        db.execute("INSERT OR IGNORE INTO journey_cells(journey_id, cell) VALUES (?,?)",
                   (body.journey_id, cell))

    # 2. bumps: the whole journey so far is analysed again, because whether a
    # shock is small or strong depends on the vehicle's normal shake (detect.py)
    events = analyse_journey(db, body.journey_id)

    if rs:
        # widen the journey's time span (SQLite's MIN(a, b) does not exist in PostgreSQL)
        first, last = rs[0].t, rs[-1].t
        db.execute("INSERT OR IGNORE INTO journey_times VALUES (?,?,?)", (body.journey_id, first, last))
        db.execute(
            "UPDATE journey_times SET first_t = CASE WHEN ? < first_t THEN ? ELSE first_t END, "
            "last_t = CASE WHEN ? > last_t THEN ? ELSE last_t END WHERE journey_id=?",
            (first, first, last, last, body.journey_id))
    db.execute("INSERT INTO batches VALUES (?)", (body.batch_id,))
    db.commit()
    return {"status": "ok", "events": len(events), "cells": len(visited)}


def _aggregate(db, cells: Optional[set] = None):
    rows = db.execute(
        "SELECT jc.cell, jc.journey_id, jc.small, jc.strong, jt.last_t "
        "FROM journey_cells jc LEFT JOIN journey_times jt ON jt.journey_id = jc.journey_id").fetchall()
    now = C.now_ms()
    acc = {}
    for r in rows:
        if cells is not None and r["cell"] not in cells:
            continue
        a = acc.setdefault(r["cell"], {"passes": 0, "small": 0, "strong": 0,
                                       "eff_passes": 0.0, "eff_bad": 0.0, "last_t": None})
        w = C.weight(r["last_t"], now)          # newer journeys count more
        a["passes"] += 1
        a["small"] += r["small"]
        a["strong"] += r["strong"]
        a["eff_passes"] += w
        a["eff_bad"] += w * (r["small"] + 3 * r["strong"])
        if r["last_t"] is not None and (a["last_t"] is None or r["last_t"] > a["last_t"]):
            a["last_t"] = r["last_t"]
    out = {}
    for cell, a in acc.items():
        cond, rate, conf = C.score_cell(a["passes"], a["small"], a["strong"], a["eff_passes"], a["eff_bad"])
        out[cell] = {"condition": cond, "bad_rate": rate, "confidence": conf,
                     "passes": a["passes"], "small": a["small"], "strong": a["strong"],
                     "effective_passes": round(a["eff_passes"], 2),
                     "effective_bad": round(a["eff_bad"], 2),
                     "age_days": None if a["last_t"] is None else round(max(0, now - a["last_t"]) / 86_400_000, 1),
                     "last_updated": a["last_t"]}  # epoch ms of the newest journey, or None
    return out


@app.get("/cells")
def get_cells(min_lat: float, min_lon: float, max_lat: float, max_lon: float):
    db = connect()
    result = []
    for cell, info in _aggregate(db).items():
        lat, lon = C.cell_center(cell)
        if min_lat <= lat <= max_lat and min_lon <= lon <= max_lon:
            result.append({"cell": cell, "lat": lat, "lon": lon, **info})
    return result


@app.get("/events")
def get_events(min_lat: float, min_lon: float, max_lat: float, max_lon: float):
    db = connect()
    rows = db.execute(
        "SELECT lat, lon, label, ptp, floor FROM events "
        "WHERE lat BETWEEN ? AND ? AND lon BETWEEN ? AND ?",
        (min_lat, max_lat, min_lon, max_lon)).fetchall()
    # severity: how many times stronger than the vehicle's normal shake
    return [{**dict(r), "severity": round(r["ptp"] / r["floor"], 1) if r["floor"] else None}
            for r in rows]


@app.post("/route-score")
def route_score(body: RouteBody):
    if len(body.points) < 2:
        raise HTTPException(400, "need at least 2 points")
    pts = C.densify([tuple(p) for p in body.points])
    route_cells = []
    for lat, lon in pts:                       # ordered, de-duplicated
        c = C.cell_of(lat, lon)
        if not route_cells or route_cells[-1] != c:
            route_cells.append(c)
    agg = _aggregate(connect(), set(route_cells))

    known = [agg[c] for c in route_cells if c in agg and agg[c]["condition"] != "insufficient"]
    coverage = len(known) / len(route_cells)
    rate = None
    if coverage < 0.2:
        condition = "insufficient"
    else:
        bad = sum(a["effective_bad"] for a in known) / len(known)   # per-cell avg, newer counts more
        passes = sum(a["effective_passes"] for a in known) / len(known)
        rate = bad / max(passes, 1e-9)
        condition = "good" if rate < 0.5 else "fair" if rate < 1.5 else "poor"
    return {
        "condition": condition,
        "coverage": round(coverage, 2),
        "coverage_label": "high" if coverage >= 0.6 else "medium" if coverage >= 0.3 else "low",
        # bumps per cell per pass (strong count triple); lower = smoother. None = not enough data
        "bad_rate": None if rate is None else round(rate, 3),
        "strong_impacts": sum(a["strong"] for a in agg.values()),
        "small_bumps": sum(a["small"] for a in agg.values()),
        "cells_on_route": len(route_cells),
    }


@app.get("/export/{journey_id}.csv", response_class=PlainTextResponse)
def export(journey_id: str):
    """Raw data + label column (from 'mark event' presses) for training."""
    db = connect()
    rows = db.execute("SELECT * FROM readings WHERE journey_id=? ORDER BY t",
                      (journey_id,)).fetchall()
    marks = db.execute("SELECT t, label FROM marks WHERE journey_id=?", (journey_id,)).fetchall()
    buf = io.StringIO()
    w = csv.writer(buf)
    w.writerow(["t", "x", "y", "z", "lat", "lon", "speed", "acc", "label"])
    for r in rows:
        label = next((m["label"] for m in marks if abs(m["t"] - r["t"]) <= 1000), "normal")
        w.writerow([r["t"], r["x"], r["y"], r["z"], r["lat"], r["lon"],
                    r["speed"], r["acc"], label])
    return buf.getvalue()


@app.get("/places")
def places(q: str = Query(..., min_length=2, max_length=200),
           lat: Optional[float] = Query(None, ge=-90, le=90),
           lon: Optional[float] = Query(None, ge=-180, le=180),
           limit: int = Query(6, ge=1, le=10),
           submit: bool = False):
    """Place suggestions for the Routes screen (India). `lat`/`lon` = where the user is,
    to rank nearby places first. `submit=true` = user pressed search (allows a slower,
    stricter fallback search)."""
    if not G.normalize_query(q) or len(G.normalize_query(q)) < 2:
        raise HTTPException(422, "query too short")
    try:
        results, source = G.search_places(q, lat, lon, limit, submit)
    except G.GeocoderBusy:
        raise HTTPException(429, "Place search is busy. Wait a few seconds and try again.")
    except G.GeocoderUnavailable:
        raise HTTPException(503, "Place search service is not reachable right now.")
    return {"query": G.normalize_query(q), "source": source, "results": results}


@app.get("/reverse")
def reverse(lat: float = Query(..., ge=-90, le=90), lon: float = Query(..., ge=-180, le=180)):
    """Area name for a point (suburb / city level only), for journey start/end labels."""
    try:
        area = G.reverse_area(lat, lon)
    except G.GeocoderBusy:
        raise HTTPException(429, "Place lookup is busy. Try again shortly.")
    except G.GeocoderUnavailable:
        raise HTTPException(503, "Place lookup service is not reachable right now.")
    if area is None:
        raise HTTPException(404, "No named area here.")
    return area


@app.get("/journeys/{journey_id}")
def journey_summary(journey_id: str):
    """What the server found in one uploaded journey."""
    db = connect()
    n = db.execute("SELECT COUNT(*) FROM readings WHERE journey_id=?", (journey_id,)).fetchone()[0]
    if n == 0:
        raise HTTPException(404, "journey not uploaded")
    ev = db.execute("SELECT label, COUNT(*) c FROM events WHERE journey_id=? GROUP BY label",
                    (journey_id,)).fetchall()
    counts = {r["label"]: r["c"] for r in ev}
    cells = db.execute("SELECT COUNT(*) FROM journey_cells WHERE journey_id=?",
                       (journey_id,)).fetchone()[0]
    return {"journey_id": journey_id, "readings": n,
            "small_bumps": counts.get("small_bump", 0),
            "strong_impacts": counts.get("strong_impact", 0),
            "cells": cells}


@app.delete("/journeys/{journey_id}")
def delete_journey(journey_id: str):
    """Privacy: remove everything the server stored for one journey, including its
    contribution to road scores. The journey id is a random id only the phone knows."""
    db = connect()
    n = db.execute("SELECT COUNT(*) FROM readings WHERE journey_id=?", (journey_id,)).fetchone()[0]
    if n == 0:
        raise HTTPException(404, "journey not uploaded")
    for table in ("readings", "marks", "events", "journey_cells", "journey_times"):
        db.execute(f"DELETE FROM {table} WHERE journey_id=?", (journey_id,))
    db.commit()
    return {"deleted": journey_id, "readings": n}


@app.get("/stats")
def stats():
    """Totals for a demo or report: how much data the system has collected."""
    db = connect()
    one = lambda sql: db.execute(sql).fetchone()[0]
    rated = one("SELECT COUNT(*) FROM (SELECT cell FROM journey_cells GROUP BY cell "
                f"HAVING COUNT(DISTINCT journey_id) >= {C.MIN_PASSES}) AS rated_cells")
    return {
        "journeys": one("SELECT COUNT(DISTINCT journey_id) FROM readings"),
        "readings": one("SELECT COUNT(*) FROM readings"),
        "events": one("SELECT COUNT(*) FROM events"),
        "strong_impacts": one("SELECT COUNT(*) FROM events WHERE label='strong_impact'"),
        "small_bumps": one("SELECT COUNT(*) FROM events WHERE label='small_bump'"),
        "cells_seen": one("SELECT COUNT(DISTINCT cell) FROM journey_cells"),
        "cells_rated": rated,
        "last_upload": one("SELECT MAX(last_t) FROM journey_times"),
    }
