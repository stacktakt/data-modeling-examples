-- Run against a populated example before reporting. Any row indicates a data error.
SELECT subscription_id, period_id, NULL AS other_period_id, 'invalid interval' AS problem
FROM rate_periods WHERE ends_at <= starts_at
UNION ALL
SELECT a.subscription_id, a.period_id, b.period_id, 'overlap'
FROM rate_periods AS a JOIN rate_periods AS b
  ON a.subscription_id = b.subscription_id AND a.period_id < b.period_id
WHERE (a.ends_at IS NULL OR b.starts_at < a.ends_at)
  AND (b.ends_at IS NULL OR a.starts_at < b.ends_at)
ORDER BY 1, 2, 3;
