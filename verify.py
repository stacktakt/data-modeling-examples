"""Run with Python 3.9+ in any directory. Only Python's standard library is used."""
import csv
import hashlib
import json
import re
import sqlite3
import subprocess
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent
CATALOG = json.loads((ROOT / 'catalog.json').read_text())
CASES = CATALOG['examples']
REFERENCE = CATALOG['reference_architecture']


def contract(path):
    """Read just the Table, column and Ref forms in these examples."""
    schema, refs, table = {}, set(), None
    for raw in path.read_text().splitlines():
        line = raw.strip()
        if not line:
            continue
        new = re.fullmatch(r'Table (\w+) \{', line)
        col = re.fullmatch(r'(\w+) (int|varchar|timestamp)(?: \[(pk|not null)\])?', line)
        ref = re.fullmatch(r'Ref: (\w+)\.(\w+) > (\w+)\.(\w+)', line)
        if new and table is None and new[1] not in schema:
            table = new[1]
            schema[table] = []
        elif col and table:
            name, kind, flag = col.groups()
            schema[table].append((name, 'INTEGER' if kind == 'int' else kind.upper(),
                                  flag is None, flag == 'pk'))
        elif line == '}' and table:
            table = None
        elif ref and table is None and ref.groups() not in refs:
            refs.add(ref.groups())
        else:
            raise ValueError(f'Unexpected DBML in {path}: {line}')
    if table is not None:
        raise ValueError(f'Unclosed table in {path}')
    return schema, refs


class ExampleTests(unittest.TestCase):
    def load(self, name):
        folder = ROOT / name
        setup, answer = (folder / 'example.sql').read_text().split('-- Answer\n')
        db = sqlite3.connect(':memory:')
        self.addCleanup(db.close)
        db.executescript(setup)
        self.assertEqual(db.execute('PRAGMA foreign_keys').fetchone()[0], 1)
        self.assertEqual(db.execute('PRAGMA foreign_key_check').fetchall(), [])
        return db, answer

    def test_reference_architecture(self):
        for key in ('model', 'dictionary', 'sql', 'results'):
            self.assertTrue((ROOT / REFERENCE[key]).is_file())
        model = json.loads((ROOT / REFERENCE['dictionary']).read_text())
        self.assertEqual(len(model['tables']), REFERENCE['tables'])
        self.assertEqual(model['relationships'], REFERENCE['relationships'])
        subprocess.run([sys.executable, '-B', 'verify.py'],
                       cwd=ROOT / 'town-business', check=True)

    def test_model_matches_sql_and_expected_rows(self):
        self.assertEqual({x['id'] for x in CASES} | {REFERENCE['id']},
                         {p.parent.name for p in ROOT.glob('*/example.sql')})
        for case in CASES:
            name = case['id']
            with self.subTest(example=name):
                directory = ROOT / name
                db, query = self.load(name)
                schema, refs = contract(directory / 'model.dbml')
                tables = db.execute("SELECT name FROM sqlite_master WHERE type='table'")
                self.assertEqual(set(schema), {row[0] for row in tables})
                actual = set()
                for table, fields in schema.items():
                    columns = db.execute(f'PRAGMA table_info("{table}")')
                    self.assertEqual(fields, [(r[1], r[2], not (r[3] or r[5]), bool(r[5]))
                                               for r in columns])
                    keys = db.execute(f'PRAGMA foreign_key_list("{table}")')
                    actual.update((table, r[3], r[2], r[4]) for r in keys)
                self.assertEqual(refs, actual)
                result = db.execute(query)
                rows = [[d[0] for d in result.description]] + [list(map(str, r)) for r in result]
                with (directory / 'expected.csv').open(newline='') as file:
                    self.assertEqual(list(csv.reader(file)), rows)
                self.assertEqual(len(rows) - 1, case['result_rows'])

    def test_single_column_change_and_baseline_hash(self):
        directory = ROOT / 'repeat-purchases'
        original = directory / 'before.dbml'
        self.assertEqual(hashlib.sha256(original.read_bytes()).hexdigest(),
                         '629fe3623cad3ddba3fc0f7d6a728adb791d3f9399a8ebe398da0346159375a0')
        tables, refs = contract(original)
        tables['orders'].append(('fully_refunded_at', 'TIMESTAMP', True, False))
        self.assertEqual((tables, refs), contract(directory / 'model.dbml'))

    def test_duplicate_order_blocked_and_late_refund(self):
        db, query = self.load('repeat-purchases')
        with self.assertRaises(sqlite3.IntegrityError):
            db.execute('INSERT INTO orders SELECT * FROM orders WHERE order_id=101')
        db.execute("UPDATE orders SET fully_refunded_at='2026-10-01 00:00:00' WHERE order_id=302")
        self.assertEqual(db.execute(query).fetchall()[2], (3, 1, 0))

    def test_join_multiplication_and_wrong_distinct_fix(self):
        db, _ = self.load('order-fanout')
        wrong = db.execute("""SELECT COUNT(*), SUM(l.amount_cents), SUM(DISTINCT l.amount_cents)
                            FROM order_lines l JOIN payments p USING(order_id)
                            WHERE order_id=1""").fetchone()
        self.assertEqual(wrong, (4, 2400, 600))

    def test_station_roles(self):
        db, query = self.load('trip-roles')
        trips = db.execute(query).fetchall()
        setup = (ROOT / 'trip-roles/example.sql').read_text().split('-- Answer\n')[0]
        bad = {'pickup_id': (14, 99, 1), 'dropoff_id': (14, 1, 99)}
        for missing in (None, *bad):
            with self.subTest(missing=missing):
                conn = sqlite3.connect(':memory:')
                self.addCleanup(conn.close)
                sql = setup
                if missing:
                    column = missing + ' INTEGER NOT NULL'
                    sql = setup.replace(column + ' REFERENCES stations(station_id)', column)
                conn.executescript(sql)
                refs = conn.execute('PRAGMA foreign_key_list(trips)')
                self.assertEqual({(r[3], r[2], r[4]) for r in refs},
                                 {(k, 'stations', 'station_id') for k in bad if k != missing})
                self.assertEqual(conn.execute(query).fetchall(), trips)
                for role, row in bad.items():
                    if role != missing:
                        with self.assertRaisesRegex(sqlite3.IntegrityError, 'FOREIGN KEY'):
                            conn.execute('INSERT INTO trips VALUES (?, ?, ?)', row)
                if missing:
                    conn.execute('INSERT INTO trips VALUES (?, ?, ?)', bad[missing])
                    self.assertEqual(conn.execute('SELECT COUNT(*) FROM trips').fetchone(), (4,))
                    self.assertEqual(conn.execute(query).fetchall(), trips)

    def test_rate_period_data_errors(self):
        db, _ = self.load('subscription-snapshot')
        audit = (ROOT / 'subscription-snapshot/audit.sql').read_text()
        self.assertEqual(db.execute(audit).fetchall(), [])
        db.execute("INSERT INTO rate_periods VALUES(6,11,'2026-11-01 00:00:00',NULL,2000)")
        db.execute("""INSERT INTO rate_periods VALUES
                    (7,21,'2026-11-02 00:00:00','2026-11-01 00:00:00',1000)""")
        self.assertEqual(db.execute(audit).fetchall(),
                         [(11, 2, 6, 'overlap'), (21, 7, None, 'invalid interval')])


if __name__ == '__main__':
    unittest.main(verbosity=2)
