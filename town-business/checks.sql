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
