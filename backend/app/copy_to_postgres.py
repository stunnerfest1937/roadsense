"""Copy everything from the SQLite file into PostgreSQL, once, after switching.
Run from backend/:

    DATABASE_URL=postgresql://user:password@host:5432/roadsense python -m app.copy_to_postgres

Reads DB_PATH (default roadsense.db). Stops without copying if the PostgreSQL
database already has readings, so running it twice does not duplicate data.
"""
import sys

from . import db as D

TABLES = ("readings", "marks", "events", "journey_cells", "journey_times", "meta", "batches")
CHUNK = 5000


def copy(sqlite_path, postgres_url):
    src = D.connect_sqlite(sqlite_path)
    dst = D.connect_postgres(postgres_url)
    if dst.execute("SELECT 1 FROM readings LIMIT 1").fetchone():
        sys.exit("PostgreSQL already has readings: nothing copied (to copy again, empty its tables first).")
    for table in TABLES:
        cur = src.execute(f"SELECT * FROM {table}")
        names = [d[0] for d in cur.description]
        sql = (f"INSERT INTO {table} ({', '.join(names)}) "
               f"VALUES ({', '.join('?' * len(names))})")
        n = 0
        while rows := cur.fetchmany(CHUNK):
            dst.executemany(sql, [tuple(r) for r in rows])
            n += len(rows)
        print(f"{table}: {n} rows")
    dst.commit()
    print("Done.")


if __name__ == "__main__":
    if not D.DATABASE_URL:
        sys.exit("Set DATABASE_URL=postgresql://user:password@host:5432/database first.")
    copy(D.DB_PATH, D.DATABASE_URL)
