import os
import sqlite3

DB_PATH = os.getenv("DB_PATH", "roadsense.db")

SCHEMA = """
CREATE TABLE IF NOT EXISTS batches (batch_id TEXT PRIMARY KEY);
CREATE TABLE IF NOT EXISTS readings (
  journey_id TEXT, t INTEGER, x REAL, y REAL, z REAL,
  lat REAL, lon REAL, speed REAL, acc REAL);
CREATE INDEX IF NOT EXISTS ix_readings_j ON readings(journey_id, t);
CREATE TABLE IF NOT EXISTS marks (journey_id TEXT, t INTEGER, label TEXT);
CREATE TABLE IF NOT EXISTS events (
  journey_id TEXT, t REAL, lat REAL, lon REAL, label TEXT, ptp REAL, floor REAL);
CREATE INDEX IF NOT EXISTS ix_events_j ON events(journey_id);
CREATE TABLE IF NOT EXISTS journey_cells (
  journey_id TEXT, cell TEXT, small INTEGER DEFAULT 0, strong INTEGER DEFAULT 0,
  PRIMARY KEY (journey_id, cell));
CREATE TABLE IF NOT EXISTS journey_times (
  journey_id TEXT PRIMARY KEY, first_t INTEGER, last_t INTEGER);
CREATE TABLE IF NOT EXISTS meta (k TEXT PRIMARY KEY, v TEXT);
"""


def connect():
    conn = sqlite3.connect(DB_PATH)
    conn.row_factory = sqlite3.Row
    _add_missing_columns(conn)
    conn.executescript(SCHEMA)
    _backfill_journey_times(conn)
    return conn


def _add_missing_columns(conn):
    """Databases from older versions: events.floor (normal shake of the journey
    when the bump happened, m/s^2) did not exist yet."""
    cols = {r[1] for r in conn.execute("PRAGMA table_info(events)")}
    if cols and "floor" not in cols:
        conn.execute("ALTER TABLE events ADD COLUMN floor REAL")
        conn.commit()


def _backfill_journey_times(conn):
    """Databases created before journey_times existed: fill it once from readings."""
    if conn.execute("SELECT 1 FROM journey_times LIMIT 1").fetchone():
        return
    conn.execute("INSERT OR IGNORE INTO journey_times "
                 "SELECT journey_id, MIN(t), MAX(t) FROM readings GROUP BY journey_id")
    conn.commit()
