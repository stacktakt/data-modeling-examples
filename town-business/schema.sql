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
