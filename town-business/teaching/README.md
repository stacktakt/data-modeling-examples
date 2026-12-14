# Town Business instructor guide

A 55-minute lab for learners who know joins, grouping and foreign keys. Learners explain why an invoice report doubles both sides, reproduce an order integrity bug, then reconcile three dates from the same order. The fixture contains 120 synthetic orders. All monetary columns use integer USD cents.

Open the [browser model](https://stacktakt.com/examples/town-business/) for the diagram. Use [the SQLite fixture](../example.sql) for queries, [the schema](../schema.sql) for physical constraints and [the data dictionary](../catalog.json) for what each table represents.

## Set up in five minutes

From the Town Business directory in the examples repository, run SQLite 3.37 or later in memory.

```sh
sqlite3 -bail :memory:
```

At the SQLite prompt, load the fixture and turn on column names.

```text
.read example.sql
.headers on
.mode column
```

The fixture prints the reference report outputs during load. Paste the exercise queries below into the same prompt. If you want learners to predict outputs without seeing them, have them load `schema.sql`, `seed.sql` and `warehouse.sql` in that order instead. Those files build the same fixture before the report queries run. Close the session to discard it.

For instructor verification from the Town Business directory, use `python3 -B teaching/verify.py`. It runs the exact SQL blocks on a fresh in-memory fixture, including the deliberate foreign-key failure. Python must be linked to SQLite 3.37 or later.

## 1. When an invoice balances at twice its value

**12 minutes.** The report below shows $320 booked and $320 captured for order 1042. Predict its intermediate row count and name the columns that would identify one intermediate row. Then fix the report at one row per order and keep failed attempts out of the cash total.

<!-- test: raw_join -->
```sql
SELECT COUNT(*) AS joined_rows,
       SUM(l.qty * l.unit_cents - l.discount_cents) AS booked_cents,
       SUM(p.amount_cents) AS captured_cents
FROM order_lines AS l
JOIN payments AS p ON p.order_id = l.order_id
WHERE l.order_id = 1042 AND p.status = 'captured';
```

**Debrief.** The join has four rows, each identified by an order line number and a payment ID. There are two lines and two captures, so each measure appears twice. The zero difference gives no independent evidence that either sum is right. The fixture records $160 collected. The error is in reporting.

<details>
<summary>Reference query and check</summary>

<!-- test: corrected_join -->
```sql
WITH bookings AS (
  SELECT order_id, SUM(qty * unit_cents - discount_cents) AS booked_cents
  FROM order_lines
  GROUP BY order_id
), captures AS (
  SELECT order_id, SUM(amount_cents) AS captured_cents
  FROM payments
  WHERE status = 'captured'
  GROUP BY order_id
)
SELECT o.order_id,
       COALESCE(b.booked_cents, 0) AS booked_cents,
       COALESCE(c.captured_cents, 0) AS captured_cents
FROM orders AS o
LEFT JOIN bookings AS b ON b.order_id = o.order_id
LEFT JOIN captures AS c ON c.order_id = o.order_id
WHERE o.order_id = 1042;
```

Expected row `1042 | 16000 | 16000`. Compare the column values with `order_bridge` in [reference results](../expected.json).

Ask why `SUM(DISTINCT amount_cents)` fails when two legitimate captures have the same value. Require learners to identify event IDs as the way to tell those captures apart.

</details>

## 2. Can a parcel contain another order's line?

**15 minutes.** Order 1042 has line 1 in two parcels. Find the order line each item in parcel 10422 belongs to. The following query limits the candidate order lines to two nearby orders so the false match is easy to see.

<!-- test: line_number_join -->
```sql
SELECT sl.line_no, sl.order_id AS parcel_order, ol.order_id AS line_order
FROM shipment_lines AS sl
JOIN order_lines AS ol ON ol.line_no = sl.line_no
WHERE sl.shipment_id = 10422 AND ol.order_id IN (1042, 1043)
ORDER BY sl.line_no, ol.order_id;
```

Ask learners to correct the join and identify the database constraint that prevents attaching order 1043's line to parcel 10422. Ask whether making `shipments.order_id` unique would solve it.

<details>
<summary>Reference query, impossible insert and check</summary>

<!-- test: order_and_line_join -->
```sql
SELECT sl.line_no, sl.order_id AS parcel_order, ol.order_id AS line_order
FROM shipment_lines AS sl
JOIN order_lines AS ol
  ON (ol.order_id, ol.line_no) = (sl.order_id, sl.line_no)
WHERE sl.shipment_id = 10422 AND ol.order_id IN (1042, 1043)
ORDER BY sl.line_no, ol.order_id;
```

The first query produces three rows, including `1 | 1042 | 1043`. The full join produces two rows, both for order 1042. The data stays valid throughout, which shows that foreign keys protect stored references while the query writer still decides how to join.

The [physical schema](../schema.sql) requires `(shipment_id, order_id)` to reference the parcel's own order and `(order_id, line_no)` to reference a real purchased line. A unique order ID on shipments would wrongly prohibit splitting an order across multiple parcels. This insert fails even though shipment 10422 and the pair `(1043, 1)` each exist.

<!-- test: impossible_parcel_line -->
```sql
INSERT INTO shipment_lines (shipment_id, order_id, line_no, qty)
VALUES (10422, 1043, 1, 1);
```

The verifier runs this on a fresh in-memory fixture and requires SQLite's foreign-key error. If you try it in your `-bail` session, SQLite exits after the expected error. Start a fresh session before continuing.

</details>

## 3. When did the return change each report?

**16 minutes.** Draw one timeline for order 1042. Identify the date and grain you need to answer each question.

1. How much did the buyer book and when?
2. When did Boston stock go back up?
3. When did net cash fall and by how much?

Have each group write one row definition for `fact_sales`, `fact_stock` and `fact_cash` before writing a query. Then ask them to explain why a join on `day_key` alone between two unaggregated fact tables can multiply rows.

<details>
<summary>Reference timeline and checks</summary>

<!-- test: bookings_on_checkout -->
```sql
SELECT d.calendar_day, COUNT(*) AS order_lines, SUM(f.booked_cents) AS booked_cents
FROM fact_sales AS f JOIN dim_day AS d USING (day_key)
WHERE f.order_id = 1042
GROUP BY d.calendar_day;
```

<!-- test: stock_snapshots -->
```sql
SELECT d.calendar_day, f.closing_qty
FROM fact_stock AS f
JOIN dim_day AS d USING (day_key)
JOIN dim_facility AS g USING (facility_key)
JOIN dim_sku AS s USING (sku_key)
WHERE g.code = 'BOS' AND s.sku_id = 1
  AND d.calendar_day IN ('2026-02-19', '2026-02-20', '2026-02-22')
ORDER BY d.calendar_day;
```

<!-- test: cash_by_posting_day -->
```sql
SELECT d.calendar_day, SUM(f.signed_cents) AS daily_net_cash_cents
FROM fact_cash AS f JOIN dim_day AS d USING (day_key)
WHERE f.order_id = 1042
GROUP BY d.calendar_day
ORDER BY d.calendar_day;
```

| Measure | Grain | Check |
| --- | --- | --- |
| Booking | One order line at checkout | Two lines on February 11, 2026 total 16000 cents |
| Closing stock | One facility, SKU and day | Boston has 97 lamps on February 19 and 98 on February 20 and 22 |
| Cash | One capture or refund at posting | 16000 cents on February 11 and -6000 on February 22, for 10000 net |

A return case opens on February 17. Restock changes inventory on February 20. The refund posts on February 22. Compare the values with the [cash and stock queries](../queries.sql) and the [expected results](../expected.json). Closing inventory is a snapshot. Summing closing balances over dates counts the same carried stock repeatedly.

**Extension.** In a disposable copy, move refund 1 from February 22 to March 1 and rebuild the warehouse. Cash should increase by 6000 cents in February and fall by 6000 in March. February bookings and February 20 stock stay fixed. The instructor verifier checks this scenario.

</details>

## Exit check

**7 minutes.** Ask each learner to hand in one observed output, a corrected query or constraint, and a case where their fix would fail if an assumption changed. Look for explicit grain and event dates, an independent numerical check and a counterexample. Use the [source tests](../verify.py) for more cases, including failed payments, duplicate events and overallocated refunds.
