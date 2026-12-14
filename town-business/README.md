# Town Business | One order, two shipments

[Explore the relationships](https://stacktakt.com/examples/town-business/) · [DBML](model.dbml) · [Runnable SQLite](example.sql) · [Data dictionary](catalog.json) · [Expected results](expected.json)

Order 1042 is paid in full. A report shows $320 billed, $320 collected and zero due. The buyer actually paid $160. Two line items joined to two captures created four rows. Following one lamp back through the returns desk reveals another trap. Stock changes on February 20 and cash changes on February 22.

This MIT-licensed reference includes 25 operational tables and nine warehouse tables, 42 foreign keys, 120 synthetic orders and a reproducible, full-refresh warehouse. Use a fresh in-memory database with SQLite 3.37 or later. There are no live connections.

```sh
sqlite3 -bail -header -column :memory: < example.sql
python3 -B verify.py
```

The first command builds the tables, loads the fixture, checks the batch and prints the [analysis queries](queries.sql). The last query returns no rows on success. The second command requires Python 3.9+ linked to SQLite 3.37+ and checks the exports and deliberately bad inputs. No packages required. Check the exit status of both commands.

## Read the model

```mermaid
erDiagram
  customers ||--o{ orders : places
  customers ||--|{ customer_history : changes
  orders ||--|{ order_lines : contains
  skus ||--o{ order_lines : priced_at_checkout
  orders ||--|{ shipments : splits
  shipments ||--|{ shipment_lines : contains
  order_lines ||--|{ shipment_lines : fulfills
  shipment_lines ||--o{ return_lines : traces
  return_cases ||--|{ return_lines : groups
  orders ||--o{ return_cases : opens
  orders ||--|{ payments : attempts
  payments ||--o{ refunds : funds
  refunds ||--|{ refund_allocations : distributes
  return_lines ||--o{ refund_allocations : credits
```

The diagram shows the closed-order business rules for a subset of tables. A foreign key alone cannot require a parent to have children. The SQL defines physical constraints and [batch checks](checks.sql) cover cross-row policies. The [full model](model.dbml) represents tables, types, indexes, nullability and references. Use [schema.sql](schema.sql) for SQLite STRICT behavior and CHECK expressions.

| Process | Row meaning | What can go wrong |
| --- | --- | --- |
| Procurement | One vendor SKU per PO line, quantities received over time | Vendor swaps fail the composite FK. Receipt totals must stay within ordered units. |
| Booking | One order and line number | Freeze unit price. The line discount applies once. A later catalog change must not rewrite the sale. |
| Fulfillment | One parcel, order and line | Order 1042 has three parcel lines for two purchased lines. A unique order ID on shipments would reject its second parcel. |
| Return | One claim on a shipped line | Multiple cases can target one shipment. Sum quantities before comparing to shipped units. |
| Settlement | One captured or refunded event | Exclude declines. A gateway event ID is unique within each stream. A refund can fund several returned lines and a line can receive several credits. |
| Stock | One facility, SKU and closing day | A receipt adds units, a shipment removes them and an inspected restock adds them back. Never add balances across days. |

## Reconcile the evidence

The February 11 order has two $60 lamps and a $48 tray with an $8 line discount. A failed attempt is followed by captures of $100 and $60. The Boston parcel holds one of the lamps and the tray. That lamp comes back. The $60 credit is applied to the $100 capture. The order retains $160 booked value and $100 net cash. The allocation carries both paths to the same order, which prevents cross-order credits.

For all 120 orders the checks expect **$13,966 booked, $320 refunded and $13,646 net cash**. Order 1060 receives two credits against one line. Order 1101 has one refund allocated across two lines. A pending return on 1111 affects neither stock nor cash. Order 1042 still counts toward repeat purchases. Order 1101 no longer does.

## Build a warehouse with four grains

| Fact | Grain and date | Dimensions | Additivity |
| --- | --- | --- | --- |
| fact_sales | One booked line, order date | day, customer version, SKU, channel | Booked cents add across lines. Count distinct orders for orders. |
| fact_fulfillment | One shipment line, ship date | day, SKU, facility | Add shipped units for the same unit of measure. |
| fact_cash | One event type and event ID, posting date | day, customer version | Sum signed cents. Refunds have a negative sign. |
| fact_stock | One closing day, facility and SKU | day, SKU, facility | Add locations for a given date. Select the last date for closing stock. |

For a booking cohort, attribute cash back to the originating order. For a cash-flow report, use the posting day. Combine facts only after bringing them to the same grain. The monthly query uses a calendar spine so a month with only refunds survives.

Customer history uses type 2 versioning. Resolve each event against a half-open interval, including the start and excluding the end. Customer 2 moves to Wholesale on February 11. January bookings remain Retail. Changes to SKU category and facility region are type 1 and restate all periods. Surrogate keys are local to this rebuild. They must not be persisted by downstream systems across refreshes.

## Operate and challenge the batch

- [Seed](seed.sql) fixes the business clock. The stock series covers 129 days from December 28, 2025 through May 5, 2026 inclusive. The opening balance before receipts is zero. The current refresh is a replacement, not an append.
- [build.py](build.py) inserts the audit gate into [warehouse.sql](warehouse.sql) before commit. A failing check requires rollback or closing the connection. For the guarded refresh use `build.load()` and enable foreign keys for each new connection. Run `python3 -B build.py` only to regenerate all four derived artifacts after a reviewed source change.
- [verify.py](verify.py) reruns the load, moves the February refund into March, verifies that both months change by exactly $60 in opposite directions and forces a bad allocation to prove rollback. It also checks each of 22 audit rules with an invalid fixture.
- Stock can never close below zero. This daily design cannot detect an intraday shortage. It assumes no transfers, no opening adjustments, no tax or freight, and inspection before credit. Reversible settlement, partial payment and multiple currency ledgers require additional event types and rules.
- Source dates are trusted ISO calendar days in UTC. A late correction can change historical totals. To reproduce information known on a previous reporting date, retain recorded time alongside effective time and archive immutable extracts.
- Agent review exercise. Ask for a query proving a second parcel belongs to the same order as the original line. Then remove the order ID from the proposed join and show a false match. Reject a proposal that only checks tracking number uniqueness. For a separate supervised edit, follow the [Claude guide](https://stacktakt.com/docs/getting-started/connect-an-ai-agent/). This kit does not provision or alter a workspace.
