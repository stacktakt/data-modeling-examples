-- Town Business | Order to cash | SQLite 3.37+ | USD cents, UTC calendar days.
-- One new, empty database only. Run with foreign keys enabled on every connection.
PRAGMA foreign_keys = ON;
BEGIN;
-- @ Demand | A buyer with a stable business identifier. Segment changes have their own clock.
CREATE TABLE customers(customer_id INTEGER PRIMARY KEY, code TEXT NOT NULL UNIQUE, joined_on TEXT NOT NULL) STRICT;
-- @ Demand | One effective segment interval per customer. The end date belongs to the next interval.
CREATE TABLE customer_history(customer_id INTEGER NOT NULL REFERENCES customers, valid_from TEXT NOT NULL,
 valid_to TEXT, segment TEXT NOT NULL CHECK(segment IN ('Retail','Trade','Wholesale')),
 PRIMARY KEY(customer_id,valid_from), CHECK(valid_to IS NULL OR valid_to>valid_from)) STRICT;
-- @ Demand | A sales channel. Channel is independent of the warehouse that ships the order.
CREATE TABLE channels(channel_id INTEGER PRIMARY KEY, name TEXT NOT NULL UNIQUE) STRICT;
-- @ Catalog | A reporting category shared by products.
CREATE TABLE categories(category_id INTEGER PRIMARY KEY, name TEXT NOT NULL UNIQUE) STRICT;
-- @ Catalog | A product family. Sellable variants have their own SKU.
CREATE TABLE products(product_id INTEGER PRIMARY KEY, category_id INTEGER NOT NULL REFERENCES categories, name TEXT NOT NULL UNIQUE) STRICT;
-- @ Catalog | One sellable variant. The SKU code is the external business key.
CREATE TABLE skus(sku_id INTEGER PRIMARY KEY, product_id INTEGER NOT NULL REFERENCES products, code TEXT NOT NULL UNIQUE, finish TEXT NOT NULL, UNIQUE(product_id,finish)) STRICT;
-- @ Catalog | One offered price per SKU and half-open date interval. Receipts keep the agreed price.
CREATE TABLE prices(sku_id INTEGER NOT NULL REFERENCES skus, valid_from TEXT NOT NULL, valid_to TEXT,
 unit_cents INTEGER NOT NULL CHECK(unit_cents>0), PRIMARY KEY(sku_id,valid_from), CHECK(valid_to IS NULL OR valid_to>valid_from)) STRICT;
-- @ Supply | A vendor identified independently of its parts.
CREATE TABLE suppliers(supplier_id INTEGER PRIMARY KEY, name TEXT NOT NULL UNIQUE) STRICT;
-- @ Supply | One sourcing option per supplier and SKU. Multiple vendors can supply the same variant.
CREATE TABLE supplier_skus(supplier_id INTEGER NOT NULL REFERENCES suppliers, sku_id INTEGER NOT NULL REFERENCES skus,
 vendor_part TEXT NOT NULL, lead_days INTEGER NOT NULL CHECK(lead_days>=0), PRIMARY KEY(supplier_id,sku_id), UNIQUE(supplier_id,vendor_part)) STRICT;
-- @ Supply | A stocking location. Multiple facilities can fulfill a single order.
CREATE TABLE facilities(facility_id INTEGER PRIMARY KEY, code TEXT NOT NULL UNIQUE, region TEXT NOT NULL) STRICT;
-- @ Supply | A purchase order placed with one vendor.
CREATE TABLE purchase_orders(po_id INTEGER PRIMARY KEY, supplier_id INTEGER NOT NULL REFERENCES suppliers, placed_on TEXT NOT NULL, UNIQUE(po_id,supplier_id)) STRICT;
-- @ Supply | One SKU commitment at an agreed cost. The composite reference prevents vendor swaps.
CREATE TABLE purchase_lines(po_id INTEGER NOT NULL, line_no INTEGER NOT NULL CHECK(line_no>0), supplier_id INTEGER NOT NULL, sku_id INTEGER NOT NULL,
 qty INTEGER NOT NULL CHECK(qty>0), cost_cents INTEGER NOT NULL CHECK(cost_cents>=0),
 PRIMARY KEY(po_id,line_no), FOREIGN KEY(po_id,supplier_id) REFERENCES purchase_orders(po_id,supplier_id),
 FOREIGN KEY(supplier_id,sku_id) REFERENCES supplier_skus(supplier_id,sku_id)) STRICT;
-- @ Supply | A physical delivery to a facility. A PO can arrive in multiple receipts.
CREATE TABLE receipts(receipt_id INTEGER PRIMARY KEY, po_id INTEGER NOT NULL REFERENCES purchase_orders, facility_id INTEGER NOT NULL REFERENCES facilities,
 received_on TEXT NOT NULL, UNIQUE(receipt_id,po_id)) STRICT;
-- @ Supply | Accepted units of a specific PO line in one receipt.
CREATE TABLE receipt_lines(receipt_id INTEGER NOT NULL, po_id INTEGER NOT NULL, line_no INTEGER NOT NULL, qty INTEGER NOT NULL CHECK(qty>0),
 PRIMARY KEY(receipt_id,line_no), FOREIGN KEY(receipt_id,po_id) REFERENCES receipts(receipt_id,po_id),
 FOREIGN KEY(po_id,line_no) REFERENCES purchase_lines(po_id,line_no)) STRICT;
-- @ Demand | One order header. Monetary totals come from the lines. Never sum a header across parcels.
CREATE TABLE orders(order_id INTEGER PRIMARY KEY, customer_id INTEGER NOT NULL REFERENCES customers, channel_id INTEGER NOT NULL REFERENCES channels,
 placed_on TEXT NOT NULL, currency TEXT NOT NULL CHECK(currency='USD'), external_id TEXT NOT NULL, UNIQUE(channel_id,external_id)) STRICT;
-- @ Demand | One purchased line. The price is frozen at checkout and the discount is for the whole line.
CREATE TABLE order_lines(order_id INTEGER NOT NULL REFERENCES orders, line_no INTEGER NOT NULL CHECK(line_no>0), sku_id INTEGER NOT NULL REFERENCES skus,
 qty INTEGER NOT NULL CHECK(qty>0), unit_cents INTEGER NOT NULL CHECK(unit_cents>0), discount_cents INTEGER NOT NULL DEFAULT 0,
 PRIMARY KEY(order_id,line_no), CHECK(discount_cents BETWEEN 0 AND qty*unit_cents)) STRICT;
-- @ Shipping | A parcel service. Tracking numbers are unique only within a carrier.
CREATE TABLE carriers(carrier_id INTEGER PRIMARY KEY, name TEXT NOT NULL UNIQUE) STRICT;
-- @ Shipping | One parcel departing one facility. The order ID can repeat.
CREATE TABLE shipments(shipment_id INTEGER PRIMARY KEY, order_id INTEGER NOT NULL REFERENCES orders, facility_id INTEGER NOT NULL REFERENCES facilities,
 carrier_id INTEGER NOT NULL REFERENCES carriers, tracking TEXT NOT NULL, shipped_on TEXT NOT NULL, delivered_on TEXT,
 UNIQUE(carrier_id,tracking), UNIQUE(shipment_id,order_id), CHECK(delivered_on IS NULL OR delivered_on>=shipped_on)) STRICT;
-- @ Shipping | Units of one order line in a parcel. A line can split and a parcel can mix lines.
CREATE TABLE shipment_lines(shipment_id INTEGER NOT NULL, order_id INTEGER NOT NULL, line_no INTEGER NOT NULL, qty INTEGER NOT NULL CHECK(qty>0),
 PRIMARY KEY(shipment_id,order_id,line_no), FOREIGN KEY(shipment_id,order_id) REFERENCES shipments(shipment_id,order_id),
 FOREIGN KEY(order_id,line_no) REFERENCES order_lines(order_id,line_no)) STRICT;
-- @ Returns | One reason code. A reason alone says nothing about restocking or cash.
CREATE TABLE return_reasons(reason_id INTEGER PRIMARY KEY, label TEXT NOT NULL UNIQUE) STRICT;
-- @ Returns | An authorization against one order. Opening the case moves neither inventory nor money.
CREATE TABLE return_cases(case_id INTEGER PRIMARY KEY, order_id INTEGER NOT NULL REFERENCES orders, opened_on TEXT NOT NULL, UNIQUE(case_id,order_id)) STRICT;
-- @ Returns | A return of units from a specific parcel line. Only a received restock puts stock back.
CREATE TABLE return_lines(return_line_id INTEGER PRIMARY KEY, case_id INTEGER NOT NULL, order_id INTEGER NOT NULL, shipment_id INTEGER NOT NULL,
 line_no INTEGER NOT NULL, reason_id INTEGER NOT NULL REFERENCES return_reasons, qty INTEGER NOT NULL CHECK(qty>0), received_on TEXT,
 disposition TEXT NOT NULL CHECK(disposition IN ('pending','restock','scrap')),
 CHECK((received_on IS NULL)=(disposition='pending')), UNIQUE(return_line_id,order_id),
 FOREIGN KEY(case_id,order_id) REFERENCES return_cases(case_id,order_id),
 FOREIGN KEY(shipment_id,order_id,line_no) REFERENCES shipment_lines(shipment_id,order_id,line_no)) STRICT;
-- @ Cash | A gateway attempt, including declines. The event key makes redelivery detectable.
CREATE TABLE payments(payment_id INTEGER PRIMARY KEY, order_id INTEGER NOT NULL REFERENCES orders, gateway_event TEXT NOT NULL UNIQUE,
 paid_on TEXT NOT NULL, amount_cents INTEGER NOT NULL CHECK(amount_cents>0), status TEXT NOT NULL CHECK(status IN ('captured','failed')),
 UNIQUE(payment_id,order_id)) STRICT;
-- @ Cash | One posted refund against one capture. Multiple refunds can settle one return.
CREATE TABLE refunds(refund_id INTEGER PRIMARY KEY, payment_id INTEGER NOT NULL, order_id INTEGER NOT NULL,
 gateway_event TEXT NOT NULL UNIQUE, posted_on TEXT NOT NULL, amount_cents INTEGER NOT NULL CHECK(amount_cents>0), UNIQUE(refund_id,order_id),
 FOREIGN KEY(payment_id,order_id) REFERENCES payments(payment_id,order_id)) STRICT;
-- @ Cash | Cents assigned from one refund to one return line. Both must belong to the same order.
CREATE TABLE refund_allocations(refund_id INTEGER NOT NULL, order_id INTEGER NOT NULL, return_line_id INTEGER NOT NULL, amount_cents INTEGER NOT NULL CHECK(amount_cents>0),
 PRIMARY KEY(refund_id,return_line_id), FOREIGN KEY(refund_id,order_id) REFERENCES refunds(refund_id,order_id),
 FOREIGN KEY(return_line_id,order_id) REFERENCES return_lines(return_line_id,order_id)) STRICT;
-- @ Warehouse | One UTC date for the reporting window. Dates serve multiple roles across facts.
CREATE TABLE dim_day(day_key INTEGER PRIMARY KEY, calendar_day TEXT NOT NULL UNIQUE, month_key INTEGER NOT NULL) STRICT;
-- @ Warehouse | One version of a customer. The durable ID repeats, the surrogate key does not.
CREATE TABLE dim_customer(customer_key INTEGER PRIMARY KEY, customer_id INTEGER NOT NULL, segment TEXT NOT NULL,
 valid_from TEXT NOT NULL, valid_to TEXT, UNIQUE(customer_id,valid_from), CHECK(valid_to IS NULL OR valid_to>valid_from)) STRICT;
-- @ Warehouse | One SKU with its current product and category. Type 1 restates classification.
CREATE TABLE dim_sku(sku_key INTEGER PRIMARY KEY, sku_id INTEGER NOT NULL UNIQUE, code TEXT NOT NULL UNIQUE, product TEXT NOT NULL, category TEXT NOT NULL) STRICT;
-- @ Warehouse | A shipping or receiving location with its current region.
CREATE TABLE dim_facility(facility_key INTEGER PRIMARY KEY, facility_id INTEGER NOT NULL UNIQUE, code TEXT NOT NULL UNIQUE, region TEXT NOT NULL) STRICT;
-- @ Warehouse | Order entry channel. Used for attribution at booking.
CREATE TABLE dim_channel(channel_key INTEGER PRIMARY KEY, channel_id INTEGER NOT NULL UNIQUE, name TEXT NOT NULL) STRICT;
-- @ Warehouse | One booked order line valued at checkout. The customer key resolves at order time.
CREATE TABLE fact_sales(order_id INTEGER NOT NULL, line_no INTEGER NOT NULL, day_key INTEGER NOT NULL REFERENCES dim_day,
 customer_key INTEGER NOT NULL REFERENCES dim_customer, sku_key INTEGER NOT NULL REFERENCES dim_sku, channel_key INTEGER NOT NULL REFERENCES dim_channel,
 qty INTEGER NOT NULL CHECK(qty>0), booked_cents INTEGER NOT NULL CHECK(booked_cents>=0), PRIMARY KEY(order_id,line_no)) STRICT;
-- @ Warehouse | One shipped order line per parcel. Shipment quantities can be summed across facilities.
CREATE TABLE fact_fulfillment(shipment_id INTEGER NOT NULL, order_id INTEGER NOT NULL, line_no INTEGER NOT NULL, day_key INTEGER NOT NULL REFERENCES dim_day,
 sku_key INTEGER NOT NULL REFERENCES dim_sku, facility_key INTEGER NOT NULL REFERENCES dim_facility, qty INTEGER NOT NULL CHECK(qty>0),
 PRIMARY KEY(shipment_id,order_id,line_no)) STRICT;
-- @ Warehouse | One posted money event. Captures are positive and refunds negative. No allocation join.
CREATE TABLE fact_cash(event_type TEXT NOT NULL, event_id INTEGER NOT NULL, order_id INTEGER NOT NULL, day_key INTEGER NOT NULL REFERENCES dim_day,
 customer_key INTEGER NOT NULL REFERENCES dim_customer, signed_cents INTEGER NOT NULL,
 PRIMARY KEY(event_type,event_id), CHECK((event_type='capture' AND signed_cents>0) OR (event_type='refund' AND signed_cents<0))) STRICT;
-- @ Warehouse | Closing stock per facility, SKU and day. Add across locations at one date, never across dates.
CREATE TABLE fact_stock(day_key INTEGER NOT NULL REFERENCES dim_day, facility_key INTEGER NOT NULL REFERENCES dim_facility,
 sku_key INTEGER NOT NULL REFERENCES dim_sku, closing_qty INTEGER NOT NULL CHECK(closing_qty>=0), PRIMARY KEY(day_key,facility_key,sku_key)) STRICT;

CREATE INDEX ix_orders_customer ON orders(customer_id,placed_on);
CREATE INDEX ix_shipments_order ON shipments(order_id);
CREATE INDEX ix_shipped_line ON shipment_lines(order_id,line_no);
CREATE INDEX ix_payments_order ON payments(order_id,status);
CREATE INDEX ix_refunds_capture ON refunds(payment_id);
CREATE INDEX ix_sales_slice ON fact_sales(day_key,customer_key);
CREATE INDEX ix_stock_series ON fact_stock(sku_key,facility_key,day_key);
COMMIT;
-- Synthetic fixtures. Fixed keys and dates make every build reproducible.
BEGIN;
INSERT INTO channels VALUES(1,'Store'),(2,'Web'),(3,'Trade desk');
INSERT INTO categories VALUES(1,'Lighting'),(2,'Storage'),(3,'Outdoor');
INSERT INTO products VALUES(1,1,'Task lamp'),(2,2,'Letter tray'),(3,3,'Planter'),(4,1,'Wall light');
INSERT INTO skus VALUES(1,1,'LAMP-BR','Brass'),(2,2,'TRAY-OA','Oak'),(3,1,'LAMP-BK','Black'),
 (4,2,'TRAY-WA','Walnut'),(5,3,'POT-CL','Clay'),(6,3,'POT-SL','Slate'),(7,4,'WALL-BR','Brass'),(8,4,'WALL-BK','Black');
INSERT INTO prices SELECT sku_id,'2025-12-01',NULL,2800+sku_id*700 FROM skus WHERE sku_id>2;
INSERT INTO prices VALUES(1,'2025-12-01','2026-02-11',5500),(1,'2026-02-11',NULL,6000),(2,'2025-12-01',NULL,4800);
INSERT INTO facilities VALUES(1,'PDX','West'),(2,'BOS','East');
INSERT INTO carriers VALUES(1,'Pine Freight'),(2,'Harbor Express');
INSERT INTO suppliers VALUES(1,'Juniper Works'),(2,'Moss Supply');
INSERT INTO supplier_skus SELECT supplier_id,sku_id,'PART-'||sku_id,5+supplier_id FROM suppliers CROSS JOIN skus;
INSERT INTO purchase_orders VALUES(1,1,'2025-12-15'),(2,2,'2025-12-16');
INSERT INTO purchase_lines SELECT po_id,sku_id,supplier_id,sku_id,100,1200+sku_id*200 FROM purchase_orders CROSS JOIN skus;
INSERT INTO receipts VALUES(11,1,1,'2025-12-28'),(12,1,1,'2025-12-30'),(21,2,2,'2025-12-29');
INSERT INTO receipt_lines SELECT receipt_id,po_id,line_no,CASE receipt_id WHEN 11 THEN 65 WHEN 12 THEN 35 ELSE 100 END FROM receipts JOIN purchase_lines USING(po_id);
WITH RECURSIVE n(i) AS (VALUES(1) UNION ALL SELECT i+1 FROM n WHERE i<20)
INSERT INTO customers SELECT i,printf('C-%03d',i),'2025-12-01' FROM n;
INSERT INTO customer_history SELECT customer_id,joined_on,CASE WHEN customer_id=2 THEN '2026-02-11' END,
 CASE WHEN customer_id%3=0 THEN 'Trade' ELSE 'Retail' END FROM customers;
INSERT INTO customer_history VALUES(2,'2026-02-11',NULL,'Wholesale');
WITH RECURSIVE n(i) AS (VALUES(1) UNION ALL SELECT i+1 FROM n WHERE i<120)
INSERT INTO orders SELECT 1000+i,1+(i-1)%20,1+i%3,date('2026-01-01','+'||(i-1)||' days'),'USD',printf('TB-%04d',1000+i) FROM n;
WITH basket AS (
 SELECT order_id,1 AS line_no,CASE order_id WHEN 1042 THEN 1 ELSE 1+order_id%8 END AS sku_id,
 CASE WHEN order_id=1042 THEN 2 ELSE 1+order_id%2 END qty,0 discount FROM orders
 UNION ALL SELECT order_id,2,CASE order_id WHEN 1042 THEN 2 ELSE 1+(order_id+3)%8 END,1,
 CASE order_id WHEN 1042 THEN 800 ELSE 300 END FROM orders WHERE order_id%3=0 OR order_id=1042 OR order_id=1101)
INSERT INTO order_lines SELECT order_id,line_no,b.sku_id,qty,p.unit_cents,discount FROM basket b
 JOIN orders USING(order_id) JOIN prices p ON p.sku_id=b.sku_id AND placed_on>=valid_from AND (valid_to IS NULL OR placed_on<valid_to);
INSERT INTO shipments SELECT order_id*10+1,order_id,1+order_id%2,1,'TB-'||order_id,date(placed_on,'+1 day'),date(placed_on,'+3 days') FROM orders;
INSERT INTO shipments VALUES(10422,1042,2,2,'TB-1042','2026-02-13','2026-02-16');
INSERT INTO shipment_lines SELECT order_id*10+1,order_id,line_no,qty FROM order_lines WHERE order_id<>1042;
INSERT INTO shipment_lines VALUES(10421,1042,1,1),(10422,1042,1,1),(10422,1042,2,1);
INSERT INTO payments SELECT order_id*10,order_id,'cap-'||order_id,placed_on,SUM(qty*unit_cents-discount_cents),'captured'
 FROM orders JOIN order_lines USING(order_id) WHERE order_id<>1042 GROUP BY order_id,placed_on;
INSERT INTO payments VALUES(10420,1042,'declined-1042','2026-02-11',16000,'failed'),
 (10421,1042,'cap-1042-a','2026-02-11',10000,'captured'),(10422,1042,'cap-1042-b','2026-02-11',6000,'captured');
INSERT INTO return_reasons VALUES(1,'Changed mind'),(2,'Damaged in transit');
INSERT INTO return_cases VALUES(1,1042,'2026-02-17'),(2,1060,'2026-03-06'),(3,1101,'2026-04-17'),(4,1111,'2026-04-28');
INSERT INTO return_lines VALUES(1,1,1042,10422,1,1,1,'2026-02-20','restock'),
 (2,2,1060,10601,1,2,1,'2026-03-09','scrap'), (3,3,1101,11011,1,1,2,'2026-04-20','restock'),
 (4,3,1101,11011,2,1,1,'2026-04-20','restock'),(5,4,1111,11111,1,1,1,NULL,'pending');
INSERT INTO refunds VALUES(1,10421,1042,'ref-1','2026-02-22',6000),(2,10600,1060,'ref-2','2026-03-11',2000),
 (3,10600,1060,'ref-3','2026-03-12',4300);
INSERT INTO refunds SELECT 4,11010,1101,'ref-4','2026-04-21',amount_cents FROM payments WHERE payment_id=11010;
INSERT INTO refund_allocations VALUES(1,1042,1,6000),(2,1060,2,2000),(3,1060,2,4300);
INSERT INTO refund_allocations SELECT 4,1101,line_no+2,qty*unit_cents-discount_cents FROM order_lines WHERE order_id=1101;
COMMIT;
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
-- A clean build returns zero rows. These are batch assertions for this closed, fully paid order set.
CREATE VIEW IF NOT EXISTS violations AS
 SELECT 'customer period overlap' rule, customer_id entity FROM customer_history a
 WHERE EXISTS (SELECT 1 FROM customer_history b WHERE a.customer_id=b.customer_id AND a.valid_from<b.valid_from AND (a.valid_to IS NULL OR a.valid_to>b.valid_from))
 UNION ALL SELECT 'price overlap',sku_id FROM prices a WHERE EXISTS
 (SELECT 1 FROM prices b WHERE a.sku_id=b.sku_id AND a.valid_from<b.valid_from AND (a.valid_to IS NULL OR a.valid_to>b.valid_from))
 UNION ALL SELECT 'segment lookup',order_id FROM orders o WHERE 1<>(SELECT COUNT(*) FROM customer_history h
 WHERE h.customer_id=o.customer_id AND placed_on>=valid_from AND (valid_to IS NULL OR placed_on<valid_to))
 UNION ALL SELECT 'price lookup',order_id FROM orders o JOIN order_lines l USING(order_id) WHERE 1<>(SELECT COUNT(*) FROM prices p
 WHERE p.sku_id=l.sku_id AND placed_on>=valid_from AND (valid_to IS NULL OR placed_on<valid_to) AND l.unit_cents=p.unit_cents)
 UNION ALL SELECT 'PO over-received',po_id FROM purchase_lines l WHERE qty<(SELECT SUM(qty) FROM receipt_lines r WHERE r.po_id=l.po_id AND r.line_no=l.line_no)
 UNION ALL SELECT 'early receipt',receipt_id FROM receipts JOIN purchase_orders USING(po_id) WHERE received_on<placed_on
 UNION ALL SELECT 'shipment timing',shipment_id FROM shipments JOIN orders USING(order_id) WHERE shipped_on<placed_on
 UNION ALL SELECT 'shipping quantity',order_id FROM order_lines l WHERE qty<>COALESCE((SELECT SUM(qty) FROM shipment_lines s WHERE s.order_id=l.order_id AND s.line_no=l.line_no),0)
 UNION ALL SELECT 'excess return',shipment_id FROM shipment_lines s WHERE qty<(SELECT SUM(qty) FROM return_lines r
 WHERE s.shipment_id=r.shipment_id AND s.order_id=r.order_id AND s.line_no=r.line_no)
 UNION ALL SELECT 'return timing',return_line_id FROM return_lines JOIN return_cases USING(case_id,order_id)
 JOIN shipments USING(shipment_id,order_id) WHERE delivered_on IS NULL OR opened_on<delivered_on OR received_on<opened_on
 UNION ALL SELECT 'invalid refund',refund_id FROM refunds JOIN payments USING(payment_id,order_id) WHERE status<>'captured' OR posted_on<paid_on
 UNION ALL SELECT 'over-refund',payment_id FROM payments p WHERE amount_cents<(SELECT SUM(amount_cents) FROM refunds r WHERE r.payment_id=p.payment_id)
 UNION ALL SELECT 'allocation mismatch',refund_id FROM refunds r WHERE amount_cents<>COALESCE((SELECT SUM(amount_cents) FROM refund_allocations a WHERE a.refund_id=r.refund_id),0)
 UNION ALL SELECT 'credit before receipt',refund_id FROM refunds JOIN refund_allocations USING(refund_id,order_id)
 JOIN return_lines USING(return_line_id,order_id) WHERE received_on IS NULL OR received_on>posted_on
 UNION ALL SELECT 'line credit exceeds net price',l.order_id FROM order_lines l JOIN return_lines r USING(order_id,line_no)
 JOIN refund_allocations a USING(return_line_id,order_id) GROUP BY l.order_id,l.line_no HAVING SUM(a.amount_cents)>l.qty*l.unit_cents-l.discount_cents
 UNION ALL SELECT 'unbalanced order',order_id FROM order_bridge WHERE booked_cents<>captured_cents OR booked_cents<=0
 UNION ALL SELECT 'sales reconciliation',order_id FROM order_bridge b WHERE booked_cents<>COALESCE((SELECT SUM(booked_cents) FROM fact_sales f WHERE f.order_id=b.order_id),0)
 UNION ALL SELECT 'cash reconciliation',order_id FROM order_bridge b WHERE net_cash_cents<>COALESCE((SELECT SUM(signed_cents) FROM fact_cash f WHERE f.order_id=b.order_id),0)
 UNION ALL SELECT 'cash event count',0 WHERE (SELECT COUNT(*) FROM fact_cash)<>((SELECT COUNT(*) FROM payments WHERE status='captured')+(SELECT COUNT(*) FROM refunds))
 UNION ALL SELECT 'fulfillment reconciliation',shipment_id FROM shipment_lines s WHERE NOT EXISTS (SELECT 1 FROM fact_fulfillment f WHERE f.shipment_id=s.shipment_id AND f.line_no=s.line_no AND f.order_id=s.order_id AND f.qty=s.qty)
 UNION ALL SELECT 'stock date coverage',source_id FROM stock_events WHERE event_on NOT IN (SELECT calendar_day FROM dim_day)
 UNION ALL SELECT 'stock reconciliation',s.sku_id FROM dim_sku s CROSS JOIN dim_facility f
 WHERE COALESCE((SELECT SUM(delta) FROM stock_events e WHERE e.sku_id=s.sku_id AND e.facility_id=f.facility_id),0)
 <> COALESCE((SELECT closing_qty FROM fact_stock a WHERE a.sku_key=s.sku_key AND a.facility_key=f.facility_key AND day_key=(SELECT MAX(day_key) FROM dim_day)),-1);
-- Stop the refresh rather than publish a partial snapshot.
CREATE TEMP TABLE refresh_gate (failures INTEGER CHECK(failures=0));
INSERT INTO refresh_gate SELECT COUNT(*) FROM violations;
DROP TABLE refresh_gate;

COMMIT;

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
