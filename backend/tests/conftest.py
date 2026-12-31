"""Tests run on a temporary SQLite file (each test file sets it). To run them on
PostgreSQL instead, give them a throwaway database:

    TEST_DATABASE_URL=postgresql://postgres@127.0.0.1:5432/roadsense_test python -m pytest -q

Its tables are dropped before every test, so never point it at real data.
DATABASE_URL is ignored here, so the tests never touch the server's database.
"""
import os

import pytest

TABLES = ("batches", "readings", "marks", "events", "journey_cells", "journey_times", "meta")


@pytest.fixture(autouse=True)
def fixed_now(monkeypatch):
    """The synthetic rides are from Nov 2023; pretend it is a minute after them so nothing decays."""
    from app import cells as C
    monkeypatch.setattr(C, "NOW_OVERRIDE", 1_700_000_100_000)


@pytest.fixture(autouse=True)
def database(monkeypatch):
    from app import db as D
    from app import main as M
    url = os.getenv("TEST_DATABASE_URL", "")
    monkeypatch.setattr(D, "DATABASE_URL", url)
    if url:
        conn = D.connect()
        for table in TABLES:
            conn.execute(f"DROP TABLE IF EXISTS {table}")
        conn.commit()                  # PostgreSQL undoes an uncommitted DROP TABLE
        conn.close()
        D._ready.discard(url)          # tables are created again on first use
        M._checked_dbs.discard(url)    # = server restarted
    yield
