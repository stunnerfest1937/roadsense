"""Bulk inserts on PostgreSQL, checked without a database."""
from app import db as D


class FakeConnection:
    """Has execute() only: executemany() would mean pipeline mode, which
    Supabase's transaction pooler does not support."""
    closed = True
    description = None

    def __init__(self):
        self.calls = []

    def cursor(self):
        return self

    def execute(self, sql, params):
        self.calls.append((sql, params))


def test_many_rows_go_in_one_statement():
    conn = FakeConnection()
    D._Postgres(conn).executemany("INSERT INTO marks VALUES (?,?,?)", [("j", 1, "a"), ("j", 2, "b")])
    assert conn.calls == [("INSERT INTO marks VALUES (%s,%s,%s),(%s,%s,%s)", ("j", 1, "a", "j", 2, "b"))]


def test_splits_at_the_parameter_limit_and_keeps_every_row():
    conn = FakeConnection()
    rows = [(i,) * 9 for i in range(20_000)]
    D._Postgres(conn).executemany("INSERT INTO readings VALUES (?,?,?,?,?,?,?,?,?)", rows)
    assert len(conn.calls) == 3
    assert all(len(params) <= D.MAX_PARAMS for _, params in conn.calls)
    assert [v for _, params in conn.calls for v in params[::9]] == list(range(20_000))


def test_no_rows_no_statement():
    conn = FakeConnection()
    D._Postgres(conn).executemany("INSERT INTO marks VALUES (?,?,?)", [])
    assert conn.calls == []
