-- Deterministic full refresh. Warehouse keys are local to this snapshot.
-- Reload dimensions and facts together. A correction to effective dates restates history.
BEGIN;
CREATE VIEW IF NOT EXISTS stock_events AS
 SELECT r.received_on event_on,r.facility_id,l.sku_id,a.qty delta,'receipt' source,r.receipt_id source_id,a.line_no
 FROM receipt_lines a JOIN receipts r USING(receipt_id,po_id) JOIN purchase_lines l USING(po_id,line_no)
 UNION ALL SELECT s.shipped_on,s.facility_id,l.sku_id,-a.qty,'shipment',s.shipment_id,a.line_no
 FROM shipment_lines a JOIN shipments s USING(shipment_id,order_id) JOIN order_lines l USING(order_id,line_no)
 UNION ALL SELECT a.received_on,s.facility_id,l.sku_id,a.qty,'restock',a.return_line_id,a.line_no
 FROM return_lines a JOIN shipments s USING(shipment_id,order_id) JOIN order_lines l USING(order_id,line_no)
 WHERE a.disposition='restock';
CREATE VIEW IF NOT EXISTS order_bridge AS
 WITH booked AS (SELECT order_id,SUM(qty*unit_cents-discount_cents) booked_cents FROM order_lines GROUP BY order_id),
 paid AS (SELECT order_id,SUM(amount_cents) captured_cents FROM payments WHERE status='captured' GROUP BY order_id),
 credit AS (SELECT order_id,SUM(amount_cents) refunded_cents FROM refunds GROUP BY order_id)
 SELECT order_id,COALESCE(booked_cents,0) booked_cents,COALESCE(captured_cents,0) captured_cents,
 COALESCE(refunded_cents,0) refunded_cents,COALESCE(captured_cents,0)-COALESCE(refunded_cents,0) net_cash_cents
 FROM orders LEFT JOIN booked USING(order_id) LEFT JOIN paid USING(order_id) LEFT JOIN credit USING(order_id);
DELETE FROM fact_stock;
DELETE FROM fact_fulfillment;
DELETE FROM fact_cash;
DELETE FROM fact_sales;
DELETE FROM dim_customer;
DELETE FROM dim_sku;
DELETE FROM dim_channel;
DELETE FROM dim_facility;
DELETE FROM dim_day;
WITH RECURSIVE days(d) AS (VALUES('2025-12-28') UNION ALL SELECT date(d,'+1 day') FROM days WHERE d<'2026-05-05')
INSERT INTO dim_day SELECT CAST(strftime('%Y%m%d',d) AS INTEGER),d,CAST(strftime('%Y%m',d) AS INTEGER) FROM days;
INSERT INTO dim_customer SELECT ROW_NUMBER() OVER(ORDER BY customer_id,valid_from),customer_id,segment,valid_from,valid_to FROM customer_history;
INSERT INTO dim_sku SELECT sku_id,sku_id,code,p.name,c.name FROM skus JOIN products p USING(product_id) JOIN categories c USING(category_id);
INSERT INTO dim_channel SELECT channel_id,channel_id,name FROM channels;
INSERT INTO dim_facility SELECT facility_id,facility_id,code,region FROM facilities;
INSERT INTO fact_sales SELECT order_id,line_no,day_key,customer_key,sku_key,channel_key,qty,qty*unit_cents-discount_cents
 FROM order_lines JOIN orders USING(order_id) JOIN dim_day ON calendar_day=placed_on JOIN dim_sku USING(sku_id)
 JOIN dim_channel USING(channel_id) JOIN dim_customer c USING(customer_id)
 WHERE placed_on>=c.valid_from AND (c.valid_to IS NULL OR placed_on<c.valid_to);
INSERT INTO fact_fulfillment SELECT shipment_id,order_id,line_no,day_key,sku_key,facility_key,a.qty
 FROM shipment_lines a JOIN shipments USING(shipment_id,order_id) JOIN order_lines USING(order_id,line_no)
 JOIN dim_day ON calendar_day=shipped_on JOIN dim_sku USING(sku_id) JOIN dim_facility USING(facility_id);
WITH events AS (
 SELECT 'capture' kind,payment_id event_id,order_id,paid_on event_on,amount_cents amount FROM payments WHERE status='captured'
 UNION ALL SELECT 'refund',refund_id,order_id,posted_on,-amount_cents FROM refunds)
INSERT INTO fact_cash SELECT kind,event_id,order_id,day_key,customer_key,amount
 FROM events JOIN orders USING(order_id) JOIN dim_day ON calendar_day=event_on JOIN dim_customer c USING(customer_id)
 WHERE event_on>=c.valid_from AND (c.valid_to IS NULL OR event_on<c.valid_to);
WITH changes AS (
 SELECT event_on,facility_id,sku_id,SUM(delta) delta FROM stock_events GROUP BY event_on,facility_id,sku_id)
INSERT INTO fact_stock SELECT day_key,facility_key,sku_key,
 SUM(COALESCE(delta,0)) OVER(PARTITION BY facility_key,sku_key ORDER BY day_key ROWS UNBOUNDED PRECEDING)
 FROM dim_day CROSS JOIN dim_facility f CROSS JOIN dim_sku s
 LEFT JOIN changes a ON a.facility_id=f.facility_id AND a.sku_id=s.sku_id AND event_on=calendar_day;
COMMIT;
