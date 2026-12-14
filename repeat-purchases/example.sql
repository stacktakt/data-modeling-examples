-- Start in an empty SQLite database. All dates are UTC.
-- Each order has been paid in the same currency. State is current, not an event log.
PRAGMA foreign_keys = ON;
CREATE TABLE customers (customer_id INTEGER PRIMARY KEY);
CREATE TABLE orders (
  order_id INTEGER PRIMARY KEY,
  customer_id INTEGER NOT NULL REFERENCES customers(customer_id),
  ordered_at TIMESTAMP NOT NULL,
  fully_refunded_at TIMESTAMP
);
INSERT INTO customers VALUES (1), (2), (3), (4), (5);
INSERT INTO orders VALUES
  (101, 1, '2026-09-01 09:00:00', NULL),
  (102, 1, '2026-09-03 18:00:00', NULL),
  (201, 2, '2026-09-04 10:00:00', NULL),
  (202, 2, '2026-09-04 18:00:00', '2026-09-07 09:00:00'),
  (301, 3, '2026-09-08 08:00:00', NULL),
  (302, 3, '2026-09-09 08:00:00', NULL), -- partial refund
  (401, 4, '2026-09-10 12:00:00', '2026-09-11 08:00:00');
-- Customer 5 has no orders.

-- Answer
WITH counts AS (
  SELECT c.customer_id,
         COUNT(DISTINCT CASE WHEN o.fully_refunded_at IS NULL THEN o.order_id END)
           AS qualifying_orders
  FROM customers AS c
  LEFT JOIN orders AS o ON o.customer_id = c.customer_id
  GROUP BY c.customer_id
)
SELECT customer_id, qualifying_orders, qualifying_orders >= 2 AS is_repeat
FROM counts ORDER BY customer_id;
