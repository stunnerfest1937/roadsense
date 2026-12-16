import csv
import io
from typing import List, Optional

from fastapi import FastAPI, HTTPException
from fastapi.responses import PlainTextResponse
from pydantic import BaseModel, Field

from . import cells as C
from .db import connect
from .detect import MAX_GPS_ERR, detect_events
from .features import make_windows

app = FastAPI(title="RoadSense Lite API")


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
    return {"ok": True}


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

    # 1. detect events
    windows = make_windows(
        [r.t / 1000 for r in rs], [r.x for r in rs], [r.y for r in rs], [r.z for r in rs],
        [r.lat for r in rs], [r.lon for r in rs], [r.speed for r in rs], [r.acc for r in rs])
    events = detect_events(windows)
    db.executemany("INSERT INTO events VALUES (?,?,?,?,?,?)",
                   [(body.journey_id, e["t"], e["lat"], e["lon"], e["label"], e["ptp"])
                    for e in events])

    # 2. every cell this journey drove through counts as one "pass"
    visited = {C.cell_of(r.lat, r.lon) for r in rs
               if r.acc <= MAX_GPS_ERR and (r.lat or r.lon)}
    for cell in visited:
        db.execute("INSERT OR IGNORE INTO journey_cells(journey_id, cell) VALUES (?,?)",
                   (body.journey_id, cell))
    for e in events:
        col = "strong" if e["label"] == "strong_impact" else "small"
        cell = C.cell_of(e["lat"], e["lon"])
        db.execute("INSERT OR IGNORE INTO journey_cells(journey_id, cell) VALUES (?,?)",
                   (body.journey_id, cell))
        db.execute(f"UPDATE journey_cells SET {col}={col}+1 WHERE journey_id=? AND cell=?",
                   (body.journey_id, cell))

    db.execute("INSERT INTO batches VALUES (?)", (body.batch_id,))
    db.commit()
    return {"status": "ok", "events": len(events), "cells": len(visited)}


def _aggregate(db, cells: Optional[set] = None):
    rows = db.execute(
        "SELECT cell, COUNT(DISTINCT journey_id) passes, SUM(small) small, SUM(strong) strong "
        "FROM journey_cells GROUP BY cell").fetchall()
    out = {}
    for r in rows:
        if cells is not None and r["cell"] not in cells:
            continue
        cond, rate, conf = C.score_cell(r["passes"], r["small"], r["strong"])
        out[r["cell"]] = {"condition": cond, "bad_rate": rate, "confidence": conf,
                          "passes": r["passes"], "small": r["small"], "strong": r["strong"]}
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
        "SELECT lat, lon, label, ptp FROM events "
        "WHERE lat BETWEEN ? AND ? AND lon BETWEEN ? AND ?",
        (min_lat, max_lat, min_lon, max_lon)).fetchall()
    return [dict(r) for r in rows]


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
    if coverage < 0.2:
        condition = "insufficient"
    else:
        bad = sum(a["small"] + 3 * a["strong"] for a in known) / len(known)  # per-cell avg
        passes = sum(a["passes"] for a in known) / len(known)
        rate = bad / max(passes, 1)
        condition = "good" if rate < 0.5 else "fair" if rate < 1.5 else "poor"
    return {
        "condition": condition,
        "coverage": round(coverage, 2),
        "coverage_label": "high" if coverage >= 0.6 else "medium" if coverage >= 0.3 else "low",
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
