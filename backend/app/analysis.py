"""Bump analysis of whole journeys.

Each upload is only part of a journey (the phone sends ~100 s per request), but
the normal shake of a vehicle needs a few minutes of context. So after every
upload the journey's stored readings are analysed again as a whole, and its
events and per-cell bump counts are replaced. That also means a bump on the
border between two uploads is counted once.

When the detection rule or its settings change, every stored journey is
analysed again once (also runnable by hand: python -m app.analysis).
"""
from . import cells as C
from .detect import RULE_VERSION, detect_events
from .features import make_windows


def analyse_journey(db, journey_id):
    rows = db.execute("SELECT t, x, y, z, lat, lon, speed, acc FROM readings "
                      "WHERE journey_id=? ORDER BY t", (journey_id,)).fetchall()
    cols = list(zip(*rows)) if rows else [[]] * 8
    t, x, y, z, lat, lon, speed, acc = cols
    windows = make_windows([v / 1000 for v in t], x, y, z, lat, lon, speed, acc)
    events = detect_events(windows)

    db.execute("DELETE FROM events WHERE journey_id=?", (journey_id,))
    db.executemany("INSERT INTO events(journey_id, t, lat, lon, label, ptp, floor) VALUES (?,?,?,?,?,?,?)",
                   [(journey_id, e["t"], e["lat"], e["lon"], e["label"], e["ptp"], e["floor"])
                    for e in events])
    db.execute("UPDATE journey_cells SET small=0, strong=0 WHERE journey_id=?", (journey_id,))
    for e in events:
        col = "strong" if e["label"] == "strong_impact" else "small"
        cell = C.cell_of(e["lat"], e["lon"])
        db.execute("INSERT OR IGNORE INTO journey_cells(journey_id, cell) VALUES (?,?)",
                   (journey_id, cell))
        db.execute(f"UPDATE journey_cells SET {col}={col}+1 WHERE journey_id=? AND cell=?",
                   (journey_id, cell))
    return events


def reanalyse_all(db):
    ids = [r[0] for r in db.execute("SELECT DISTINCT journey_id FROM readings")]
    for jid in ids:
        analyse_journey(db, jid)
    db.execute("INSERT INTO meta(k, v) VALUES ('rule', ?) ON CONFLICT(k) DO UPDATE SET v=excluded.v",
               (RULE_VERSION,))
    db.commit()
    return len(ids)


def reanalyse_if_rule_changed(db):
    row = db.execute("SELECT v FROM meta WHERE k='rule'").fetchone()
    if row is None or row[0] != RULE_VERSION:
        n = reanalyse_all(db)
        if n:
            print(f"Bump detection changed: analysed {n} stored journeys again.")


if __name__ == "__main__":
    from .db import connect
    print(f"Analysed {reanalyse_all(connect())} journeys with rule {RULE_VERSION}.")
