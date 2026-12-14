-- Each period starts inclusively and ends exclusively. Fixed-width UTC timestamps.
-- Use a single currency. A subscription has at most one active rate at an instant.
PRAGMA foreign_keys = ON;
CREATE TABLE accounts (account_id INTEGER PRIMARY KEY);
CREATE TABLE subscriptions (
  subscription_id INTEGER PRIMARY KEY,
  account_id INTEGER NOT NULL REFERENCES accounts(account_id)
);
CREATE TABLE rate_periods (
  period_id INTEGER PRIMARY KEY,
  subscription_id INTEGER NOT NULL REFERENCES subscriptions(subscription_id),
  starts_at TIMESTAMP NOT NULL,
  ends_at TIMESTAMP,
  monthly_cents INTEGER NOT NULL
);
INSERT INTO accounts VALUES (1), (2), (3), (4);
INSERT INTO subscriptions VALUES (11,1), (12,1), (21,2), (31,3);
INSERT INTO rate_periods VALUES
  (1, 11, '2026-09-01 00:00:00', '2026-10-01 00:00:00', 2000),
  (2, 11, '2026-10-01 00:00:00', NULL, 3000),
  (3, 12, '2026-09-12 10:00:00', NULL, 500),
  (4, 21, '2026-09-10 05:00:00', '2026-10-01 00:00:00', 1500),
  (5, 31, '2026-10-02 00:00:00', NULL, 4000);

-- Answer
WITH moments(as_of) AS (
  VALUES ('2026-09-30 23:59:59'), ('2026-10-01 00:00:00')
), active AS (
  SELECT m.as_of, s.account_id, s.subscription_id, r.monthly_cents
  FROM moments AS m
  JOIN rate_periods AS r ON r.starts_at <= m.as_of
    AND (r.ends_at IS NULL OR m.as_of < r.ends_at)
  JOIN subscriptions AS s ON s.subscription_id = r.subscription_id
)
SELECT m.as_of, a.account_id, COUNT(x.subscription_id) AS active_subscriptions,
       COALESCE(SUM(x.monthly_cents), 0) AS monthly_cents
FROM moments AS m CROSS JOIN accounts AS a
LEFT JOIN active AS x ON x.as_of = m.as_of AND x.account_id = a.account_id
GROUP BY m.as_of, a.account_id ORDER BY m.as_of, a.account_id;
