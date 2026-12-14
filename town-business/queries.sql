-- 1. Compare the actual amounts with the tempting raw join for order 1042.
SELECT order_id,booked_cents,captured_cents,refunded_cents,net_cash_cents FROM order_bridge WHERE order_id=1042;
SELECT COUNT(*) AS pairs, SUM(qty*unit_cents-discount_cents) AS wrong_booked, SUM(amount_cents) AS wrong_paid
FROM order_lines JOIN payments USING(order_id) WHERE order_id=1042 AND status='captured';

-- 2. Follow order 1042 without conflating the shipment, return and refund dates.
SELECT source,event_on,facility_id,line_no,delta FROM stock_events
WHERE (source='shipment' AND source_id IN (10421,10422)) OR (source='restock' AND source_id=1)
ORDER BY event_on,line_no;
SELECT event_type,event_id,calendar_day,signed_cents,
 SUM(signed_cents) OVER (ORDER BY day_key,event_id ROWS UNBOUNDED PRECEDING) AS balance_cents
FROM fact_cash JOIN dim_day USING(day_key) WHERE order_id=1042 ORDER BY day_key,event_id;

-- 3. Compare booked value by the actual customer version at checkout.
SELECT order_id,calendar_day,customer_key,segment,SUM(booked_cents) AS booked_cents
FROM fact_sales JOIN dim_day USING(day_key) JOIN dim_customer USING(customer_key)
WHERE customer_id=2 GROUP BY order_id,calendar_day,customer_key,segment ORDER BY order_id;

-- 4. Closing stock at a single instant. The return restores a lamp on February 20.
SELECT calendar_day,code,closing_qty FROM fact_stock JOIN dim_day USING(day_key)
JOIN dim_facility USING(facility_key) WHERE sku_key=1 AND facility_key=2
AND day_key IN (20260212,20260213,20260219,20260220,20260222) ORDER BY day_key;

-- 5. Aggregate the two facts independently to the same month before joining.
WITH sales AS (SELECT month_key,SUM(booked_cents) bookings FROM fact_sales JOIN dim_day USING(day_key) GROUP BY month_key),
cash AS (SELECT month_key,SUM(signed_cents) net_cash FROM fact_cash JOIN dim_day USING(day_key) GROUP BY month_key)
SELECT month_key, bookings, net_cash FROM (SELECT DISTINCT month_key FROM dim_day)
LEFT JOIN sales USING(month_key) LEFT JOIN cash USING(month_key) WHERE bookings IS NOT NULL OR net_cash IS NOT NULL ORDER BY month_key;

-- 6. A repeat buyer has at least two distinct orders with positive net cash at this cutoff.
WITH per_order AS (
 SELECT order_id,SUM(signed_cents) AS balance FROM fact_cash WHERE day_key<=20260505 GROUP BY order_id)
SELECT c.customer_id,COUNT(CASE WHEN balance>0 THEN o.order_id END) AS qualifying_orders
FROM customers c LEFT JOIN orders o USING(customer_id) LEFT JOIN per_order USING(order_id)
GROUP BY c.customer_id ORDER BY c.customer_id;

-- 7. Empty is the passing result. Check the exit status as well.
SELECT rule,entity FROM violations ORDER BY rule,entity;
