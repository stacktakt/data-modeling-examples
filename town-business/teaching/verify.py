"""Verify the teaching guide against the Town Business SQLite fixture."""
from pathlib import Path
import json
import re
import sqlite3
import sys


LESSON = Path(__file__).resolve().parent
FIXTURE = LESSON.parent
EXPECTED = {
    "raw_join": [(4, 32000, 32000)],
    "corrected_join": [(1042, 16000, 16000)],
    "line_number_join": [(1, 1042, 1042), (1, 1042, 1043), (2, 1042, 1042)],
    "order_and_line_join": [(1, 1042, 1042), (2, 1042, 1042)],
    "bookings_on_checkout": [("2026-02-11", 2, 16000)],
    "stock_snapshots": [("2026-02-19", 97), ("2026-02-20", 98), ("2026-02-22", 98)],
    "cash_by_posting_day": [("2026-02-11", 16000), ("2026-02-22", -6000)],
}


def verify(fixture: Path) -> None:
    snippets = re.findall(
        r"<!-- test: (\w+) -->\s*```sql\n(.*?)\n```",
        (LESSON / "README.md").read_text(encoding="utf-8"),
        re.DOTALL,
    )
    queries = dict(snippets)
    assert len(snippets) == len(queries) == len(EXPECTED) + 1
    assert set(queries) == EXPECTED.keys() | {"impossible_parcel_line"}
    with sqlite3.connect(":memory:") as db:
        db.executescript((fixture / "example.sql").read_text(encoding="utf-8"))
        assert db.execute("PRAGMA foreign_keys").fetchone() == (1,)
        for name, expected in EXPECTED.items():
            assert db.execute(queries[name]).fetchall() == expected, name
        assert db.execute("SELECT order_id FROM shipments WHERE shipment_id=10422").fetchone() == (1042,)
        assert db.execute("SELECT 1 FROM order_lines WHERE order_id=1043 AND line_no=1").fetchone()
        try:
            db.execute(queries["impossible_parcel_line"])
        except sqlite3.IntegrityError as error:
            assert "FOREIGN KEY" in str(error)
        else:
            raise AssertionError("Cross-order parcel line unexpectedly accepted")
        db.rollback()

        def monthly_cash():
            return dict(db.execute("""
                SELECT d.month_key, SUM(f.signed_cents)
                FROM fact_cash AS f JOIN dim_day AS d USING (day_key)
                GROUP BY d.month_key
                """))

        before = monthly_cash()
        reference = json.loads((fixture / "expected.json").read_text(encoding="utf-8"))
        monthly_report = next(item for item in reference if item["columns"] == ["month_key", "bookings", "net_cash"])
        assert before == {month: cash for month, _, cash in monthly_report["rows"]}
        db.execute("UPDATE refunds SET posted_on='2026-03-01' WHERE refund_id=1")
        db.commit()
        warehouse = (fixture / "warehouse.sql").read_text(encoding="utf-8")
        checks = (fixture / "checks.sql").read_text(encoding="utf-8")
        db.executescript(warehouse.replace("COMMIT;", checks + "\nCOMMIT;"))
        after = monthly_cash()
        assert after == {**before, 202602: before[202602] + 6000, 202603: before[202603] - 6000}
        assert db.execute(queries["bookings_on_checkout"]).fetchall() == EXPECTED["bookings_on_checkout"]
        assert db.execute(queries["stock_snapshots"]).fetchall() == EXPECTED["stock_snapshots"]
    print("Teaching lab passed: seven queries, one rejected insert and one late refund.")


if __name__ == "__main__":
    if sqlite3.sqlite_version_info < (3, 37):
        raise SystemExit("Python must be linked to SQLite 3.37 or later.")
    verify(Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else FIXTURE)
