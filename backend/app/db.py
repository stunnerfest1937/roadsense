"""Database: PostgreSQL when DATABASE_URL is set, otherwise a SQLite file.

    DATABASE_URL=postgresql://user:password@host:5432/roadsense                  # PostgreSQL
    DATABASE_URL=postgresql://user:password@host:5432/roadsense?sslmode=require  # hosted, over TLS
    (not set)                                                                    # SQLite file DB_PATH

Tables are created on first use in both cases. The rest of the app writes
SQLite-style SQL (? placeholders, INSERT OR IGNORE); for PostgreSQL, connect()
returns a small wrapper that translates those and returns rows that work like sqlite3.Row.
"""
import os
import re
import sqlite3
from decimal import Decimal
from urllib.parse import urlparse

DB_PATH = os.getenv("DB_PATH", "roadsense.db")
DATABASE_URL = os.getenv("DATABASE_URL", "")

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

# Same tables for PostgreSQL. Its INTEGER is 32-bit and REAL is 4 bytes, too small for
# epoch-millisecond times and GPS coordinates, so BIGINT and DOUBLE PRECISION.
POSTGRES_SCHEMA = [
    "CREATE TABLE IF NOT EXISTS batches (batch_id TEXT PRIMARY KEY)",
    """CREATE TABLE IF NOT EXISTS readings (
      journey_id TEXT, t BIGINT, x DOUBLE PRECISION, y DOUBLE PRECISION, z DOUBLE PRECISION,
      lat DOUBLE PRECISION, lon DOUBLE PRECISION, speed DOUBLE PRECISION, acc DOUBLE PRECISION)""",
    "CREATE INDEX IF NOT EXISTS ix_readings_j ON readings (journey_id, t)",
    "CREATE TABLE IF NOT EXISTS marks (journey_id TEXT, t BIGINT, label TEXT)",
    """CREATE TABLE IF NOT EXISTS events (
      journey_id TEXT, t DOUBLE PRECISION, lat DOUBLE PRECISION, lon DOUBLE PRECISION,
      label TEXT, ptp DOUBLE PRECISION, floor DOUBLE PRECISION)""",
    "CREATE INDEX IF NOT EXISTS ix_events_j ON events (journey_id)",
    """CREATE TABLE IF NOT EXISTS journey_cells (
      journey_id TEXT, cell TEXT, small INTEGER DEFAULT 0, strong INTEGER DEFAULT 0,
      PRIMARY KEY (journey_id, cell))""",
    """CREATE TABLE IF NOT EXISTS journey_times (
      journey_id TEXT PRIMARY KEY, first_t BIGINT, last_t BIGINT)""",
    "CREATE TABLE IF NOT EXISTS meta (k TEXT PRIMARY KEY, v TEXT)",
]

MAX_PARAMS = 65535   # PostgreSQL's limit for one statement

_ready = set()   # PostgreSQL databases whose tables were already checked by this process


def target():
    """Which database connect() opens: the PostgreSQL URL or the SQLite file path."""
    return DATABASE_URL or DB_PATH


def connect():
    if DATABASE_URL:
        return connect_postgres(DATABASE_URL)
    return connect_sqlite(DB_PATH)


def connect_sqlite(path):
    conn = sqlite3.connect(path)
    conn.row_factory = sqlite3.Row
    _add_missing_columns(conn)
    conn.executescript(SCHEMA)
    _backfill_journey_times(conn)
    return conn


def connect_postgres(url):
    import psycopg   # only needed when PostgreSQL is used

    u = urlparse(url)
    if u.scheme not in ("postgres", "postgresql") or not u.path.strip("/"):
        raise ValueError("DATABASE_URL must look like postgresql://user:password@host:5432/database")
    # prepare_threshold=None: no server-side prepared statements, so pooled connection
    # strings (Supabase, Neon "-pooler") work too.
    conn = _Postgres(psycopg.connect(url, connect_timeout=10, prepare_threshold=None))
    if url not in _ready:
        # Lock first: two server instances starting at once must not create the same table twice.
        conn.execute("SELECT pg_advisory_xact_lock(4242)")
        for statement in POSTGRES_SCHEMA:
            conn.execute(statement)
        conn.commit()
        _ready.add(url)
        print(f"Database: PostgreSQL '{u.path.strip('/')}' on {u.hostname}:{u.port or 5432}")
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


# ---- PostgreSQL: the small part of sqlite3's interface the app uses -----------

def _postgres_sql(sql, has_params):
    if sql.lstrip().upper().startswith("INSERT OR IGNORE"):
        sql = sql.replace("INSERT OR IGNORE", "INSERT", 1) + " ON CONFLICT DO NOTHING"
    if has_params:   # psycopg formats with %, so a literal % must be doubled
        sql = sql.replace("%", "%%").replace("?", "%s")
    return sql


def _plain(v):
    # PostgreSQL returns SUM() of BIGINT and AVG() as Decimal; SQLite gives int or float.
    if isinstance(v, Decimal):
        return int(v) if v == v.to_integral_value() else float(v)
    return v


class Row(tuple):
    """A result row readable as r[0] or r["name"], and dict(r), like sqlite3.Row."""

    def __new__(cls, values, index):
        row = super().__new__(cls, (_plain(v) for v in values))
        row._index = index
        return row

    def __getitem__(self, key):
        if isinstance(key, str):
            key = self._index[key]
        return tuple.__getitem__(self, key)

    def keys(self):
        return list(self._index)


class _Cursor:
    def __init__(self, cur):
        self._cur = cur
        self._index = {d.name: i for i, d in enumerate(cur.description or ())}

    def fetchone(self):
        r = self._cur.fetchone()
        return None if r is None else Row(r, self._index)

    def fetchall(self):
        return [Row(r, self._index) for r in self._cur.fetchall()]

    def __iter__(self):
        return iter(self.fetchall())


class _Postgres:
    def __init__(self, conn):
        self._conn = conn

    def execute(self, sql, params=()):
        cur = self._conn.cursor()
        cur.execute(_postgres_sql(sql, bool(params)), tuple(params) or None)
        return _Cursor(cur)

    def executemany(self, sql, seq):
        """For "INSERT ... VALUES (?,?)" only. Sends many rows per statement: psycopg's own
        executemany uses pipeline mode, which Supabase's transaction pooler does not support."""
        rows = [tuple(p) for p in seq]
        if not rows:
            return
        head, one_row = re.fullmatch(r"(.*\bVALUES\s*)(\([?,\s]+\))\s*", sql, re.S | re.I).groups()
        size = MAX_PARAMS // len(rows[0])
        for i in range(0, len(rows), size):
            part = rows[i:i + size]
            self.execute(head + ",".join([one_row] * len(part)), [v for row in part for v in row])

    def commit(self):
        self._conn.commit()

    def rollback(self):
        self._conn.rollback()

    def close(self):
        if not self._conn.closed:
            self._conn.close()

    def __del__(self):   # the app opens one connection per request and never closes it
        try:
            self.close()
        except Exception:
            pass
