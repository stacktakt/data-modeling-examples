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
