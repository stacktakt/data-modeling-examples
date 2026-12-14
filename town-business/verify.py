"""Run python3 -B verify.py with SQLite >= 3.37. Uses only disposable in-memory databases."""
import sqlite3
import unittest
from build import read, load, script, payload, metadata, results

class Contract(unittest.TestCase):
    def setUp(self):
        self.db = sqlite3.connect(':memory:',isolation_level=None)
        self.addCleanup(self.db.close)
        self.db.executescript(script())
        self.q=self.db.execute

    def value(self,sql):
        return self.q(sql).fetchone()[0]

    def test_export_parity(self):
        self.assertEqual(self.value('PRAGMA integrity_check'),'ok')
        self.assertEqual(self.q('PRAGMA foreign_key_check').fetchall(),[])
        self.assertEqual(self.value('PRAGMA foreign_keys'),1)
        self.assertEqual(self.value('SELECT count(*) FROM violations'),0)
        tables=metadata(self.db)
        self.assertEqual(len(tables),34)
        self.assertEqual(sum(len(m['refs']) for m in tables.values()),42)
        for table,meta in tables.items():
            self.assertGreater(meta['rows'],0,table)
            self.assertTrue(any(c['key'] for c in meta['columns']),table)
        for path,expected in payload(self.db).items():
            self.assertEqual(read(path),expected,path)
        with sqlite3.connect(':memory:') as other:
            other.executescript(read('example.sql'))
            self.assertEqual(results(other),results(self.db))

    def test_money_and_grains(self):
        self.assertEqual(self.q('SELECT * FROM order_bridge WHERE order_id=1042').fetchone(),(1042,16000,16000,6000,10000))
        self.assertEqual(self.q('SELECT COUNT(*),SUM(booked_cents),SUM(refunded_cents),SUM(net_cash_cents) FROM order_bridge').fetchone(),(120,1396600,32000,1364600))
        self.assertEqual(results(self.db)[1]['rows'],[[4,32000,32000]])
        self.assertEqual(self.value('SELECT COUNT(*) FROM fact_cash WHERE order_id=1042'),3)
        self.assertEqual(self.value('SELECT COUNT(DISTINCT shipment_id) FROM fact_fulfillment WHERE order_id=1042 AND line_no=1'),2)
        self.assertEqual(self.value('SELECT COUNT(*) FROM refund_allocations WHERE refund_id=4'),2)
        self.assertEqual(self.value('SELECT COUNT(*) FROM refund_allocations WHERE return_line_id=2'),2)
        self.assertEqual(self.value('SELECT net_cash_cents FROM order_bridge WHERE order_id=1101'),0)
        self.assertEqual(results(self.db)[7]['rows'][0],[1,5])

    def test_effective_boundaries(self):
        self.assertEqual(self.q("SELECT DISTINCT segment FROM fact_sales JOIN dim_customer USING(customer_key) WHERE order_id=1042").fetchall(),[('Wholesale',)])
        self.assertEqual(self.value('SELECT segment FROM fact_sales JOIN dim_customer USING(customer_key) WHERE order_id=1022'),'Retail')
        for d,v in [('2026-02-10',5500),('2026-02-11',6000)]:
            self.assertEqual(self.q('SELECT unit_cents FROM prices WHERE sku_id=1 AND ?>=valid_from AND (?<valid_to OR valid_to IS NULL)',(d,d)).fetchall(),[(v,)])
        self.assertEqual(self.value('SELECT COUNT(*) FROM fact_stock'),129*16)
        self.assertEqual([r[-1] for r in results(self.db)[5]['rows']],[98,97,97,98,98])
        self.assertEqual(self.value("SELECT COUNT(*) FROM stock_events WHERE source='restock' AND source_id IN (2,5)"),0)

    def test_immediate_constraints(self):
        for change in [
            "UPDATE payments SET gateway_event='cap-1042-a' WHERE payment_id=10422",
            "UPDATE shipment_lines SET order_id=1041 WHERE shipment_id=10421",
            "UPDATE refund_allocations SET return_line_id=2 WHERE refund_id=1",
            "UPDATE purchase_lines SET supplier_id=2 WHERE po_id=1",
            "UPDATE customer_history SET valid_to=valid_from WHERE customer_id=2",
            "UPDATE order_lines SET discount_cents=999999 WHERE order_id=1042",
            "UPDATE order_lines SET qty=0 WHERE order_id=1042",
            "UPDATE order_lines SET qty=1.5 WHERE order_id=1042",
            "UPDATE orders SET currency='EUR' WHERE order_id=1042",
            "UPDATE return_lines SET disposition='restock' WHERE return_line_id=5",
            "INSERT INTO order_lines SELECT * FROM order_lines WHERE order_id=1042"]:
            with self.subTest(change=change), self.assertRaises(sqlite3.IntegrityError):
                self.q(change)

    def test_batch_exceptions(self):
        cases=[
          ('customer period overlap',"UPDATE customer_history SET valid_to='2026-02-12' WHERE customer_id=2 AND valid_to IS NOT NULL"),
          ('price overlap',"UPDATE prices SET valid_to='2026-02-12' WHERE sku_id=1 AND valid_to IS NOT NULL"),
          ('segment lookup',"UPDATE customer_history SET valid_from='2026-02-12' WHERE customer_id=2 AND valid_to IS NULL"),
          ('price lookup','UPDATE order_lines SET unit_cents=5999 WHERE order_id=1042 AND line_no=1'),
          ('PO over-received','UPDATE receipt_lines SET qty=101 WHERE receipt_id=11'),
          ('early receipt',"UPDATE receipts SET received_on='2025-12-01' WHERE receipt_id=11"),
          ('shipment timing',"UPDATE shipments SET shipped_on='2025-12-01' WHERE shipment_id=10421"),
          ('shipping quantity','UPDATE shipment_lines SET qty=4 WHERE shipment_id=10421'),
          ('excess return','UPDATE return_lines SET qty=2 WHERE return_line_id=1'),
          ('return timing',"UPDATE return_cases SET opened_on='2026-02-12' WHERE case_id=1"),
          ('invalid refund','UPDATE refunds SET payment_id=10420 WHERE refund_id=1'),
          ('over-refund','UPDATE refunds SET amount_cents=10001 WHERE refund_id=1'),
          ('allocation mismatch','DELETE FROM refund_allocations WHERE refund_id=1'),
          ('credit before receipt',"UPDATE refunds SET posted_on='2026-02-19' WHERE refund_id=1"),
          ('line credit exceeds net price','UPDATE refund_allocations SET amount_cents=12001 WHERE refund_id=1'),
          ('unbalanced order',"UPDATE payments SET status='failed' WHERE payment_id=10421"),
          ('sales reconciliation','DELETE FROM fact_sales WHERE order_id=1042'),
          ('cash reconciliation','DELETE FROM fact_cash WHERE order_id=1042'),
          ('cash event count','DELETE FROM fact_cash WHERE order_id=1042'),
          ('fulfillment reconciliation','DELETE FROM fact_fulfillment WHERE order_id=1042'),
          ('stock date coverage',"UPDATE receipts SET received_on='2026-05-06' WHERE receipt_id=11"),
          ('stock reconciliation','UPDATE fact_stock SET closing_qty=0 WHERE day_key=20260505')]
        for rule,change in cases:
            with self.subTest(rule=rule):
                self.q('SAVEPOINT bad')
                self.q(change)
                found={x[0] for x in self.q('SELECT rule FROM violations')}
                self.q('ROLLBACK TO bad')
                self.q('RELEASE bad')
                self.assertIn(rule,found)

    def test_refresh_and_late_correction(self):
        before=results(self.db)
        self.db.executescript(load())
        self.assertEqual(before,results(self.db))
        self.q("UPDATE refunds SET posted_on='2026-03-01' WHERE refund_id=1")
        self.db.executescript(load())
        after=results(self.db)
        self.assertEqual(after[0],before[0])
        self.assertEqual(after[6]['rows'][1][2]-before[6]['rows'][1][2],6000)
        self.assertEqual(after[6]['rows'][2][2]-before[6]['rows'][2][2],-6000)
        self.q('UPDATE refunds SET amount_cents=5999 WHERE refund_id=1')
        with self.assertRaises(sqlite3.IntegrityError):
            self.db.executescript(load())
        self.db.rollback()
        self.assertEqual(self.value("SELECT signed_cents FROM fact_cash WHERE event_type='refund' AND event_id=1"),-6000)

if __name__=='__main__':
    unittest.main(verbosity=2)
