-- One currency. Amounts are integer cents. No taxes, discounts or refunds.
PRAGMA foreign_keys = ON;
CREATE TABLE orders (
  order_id INTEGER PRIMARY KEY,
  ordered_at TIMESTAMP NOT NULL
);
CREATE TABLE order_lines (
  line_id INTEGER PRIMARY KEY,
  order_id INTEGER NOT NULL REFERENCES orders(order_id),
  amount_cents INTEGER NOT NULL
);
CREATE TABLE payments (
  payment_id INTEGER PRIMARY KEY,
  order_id INTEGER NOT NULL REFERENCES orders(order_id),
  amount_cents INTEGER NOT NULL,
  status VARCHAR NOT NULL
);
INSERT INTO orders VALUES
  (1, '2026-09-01 12:00:00'), (2, '2026-09-02 11:00:00'),
  (3, '2026-09-03 10:00:00'), (4, '2026-09-04 09:00:00');
INSERT INTO order_lines VALUES
  (11, 1, 600), (12, 1, 600),
  (21, 2, 1200), (31, 3, 1000), (41, 4, 700);
INSERT INTO payments VALUES
  (101, 1, 500, 'captured'), (102, 1, 700, 'captured'),
  (201, 2, 1200, 'failed'), (202, 2, 300, 'captured'),
  (401, 4, 750, 'captured');

-- Answer
WITH billed AS (
  SELECT order_id, SUM(amount_cents) AS billed_cents
  FROM order_lines GROUP BY order_id
), paid AS (
  SELECT order_id, SUM(amount_cents) AS paid_cents
  FROM payments WHERE status = 'captured' GROUP BY order_id
), totals AS (
  SELECT o.order_id, COALESCE(b.billed_cents, 0) AS billed_cents,
         COALESCE(p.paid_cents, 0) AS paid_cents
  FROM orders AS o
  LEFT JOIN billed AS b ON b.order_id = o.order_id
  LEFT JOIN paid AS p ON p.order_id = o.order_id
)
SELECT order_id, billed_cents, paid_cents, billed_cents - paid_cents AS balance_cents
FROM totals ORDER BY order_id;
