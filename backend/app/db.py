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
  journey_id TEXT, t REAL, lat REAL, lon REAL, label TEXT, ptp REAL);
CREATE TABLE IF NOT EXISTS journey_cells (
  journey_id TEXT, cell TEXT, small INTEGER DEFAULT 0, strong INTEGER DEFAULT 0,
  PRIMARY KEY (journey_id, cell));
"""


def connect():
    conn = sqlite3.connect(DB_PATH)
    conn.row_factory = sqlite3.Row
    conn.executescript(SCHEMA)
    return conn
