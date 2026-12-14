# Town Business regression cases

Town Business is a synthetic example with a SQLite fixture, a DBML diagram and a warehouse. Run the fixture with SQLite 3.37 or later. The data uses integer USD cents and UTC calendar dates. [Fixture and source tests](https://github.com/stacktakt/data-modeling-examples/tree/main/town-business) · [Interactive ER diagram](https://stacktakt.com/examples/town-business/)

## Reproduce

From the examples repository root, inspect `town-business/schema.sql`, `town-business/queries.sql` and `town-business/expected.json`. Run the checked-in fixture in memory.

```sh
sqlite3 -bail -header -column :memory: < town-business/example.sql
python3 -B town-business/verify.py
```

To explore extra SQL in one session, run `sqlite3 -bail :memory:` from the repository root and enter `.read town-business/example.sql`. If Python uses an older SQLite version, use the CLI for the displayed results and note the verification limit.

## Cases to work without the answer

1. A report shows 32000 cents booked, 32000 captured and zero due for order 1042. Which join could produce that result while the actual payments total 16000? Demonstrate how to test both sides independently. What would happen if two actual captures had the same amount?
2. Parcel 10422 contains two lines from order 1042. An analyst joined on `line_no` and found line 1 from order 1043. Which constraint would reject a stored cross-order link, and why can the report still show it? Explain why one shipment per order is the wrong rule.
3. Order 1042's lamp comes back three days after the return case opens. The cash refund posts two days after restock. Which dates and grains do booking, stock and cash need? What changes if the refund posts March 1? Which segment should order 1042 show when compared with order 1022?

## Evidence for review

| Claim | Reference evidence | Expected |
| --- | --- | --- |
| A balanced result can still be wrong | Compare row count and totals from the raw `order_lines` to `payments` join with `order_bridge`, with cash filtered to captured payments | Four joined rows and 32000 cents on each side. Two captures of 10000 and 6000. The bridge has 16000 booked, 16000 captured and 6000 refunded. |
| A parcel can split an order line without borrowing another order’s line | `shipment_lines` joins `order_lines` on `(order_id, line_no)`. Its `(shipment_id, order_id)` must reference the same parcel and order in `shipments`. | Order 1042’s line 1 appears in two parcels. A join on `line_no` alone can return a row for order 1043. Trying to associate parcel 10422 with `(1043, 1)` fails its composite foreign key. |
| Stock moves before cash | `return_cases.opened_on`, received restock in `stock_events` and posting day in `fact_cash` | The case opens February 17, 2026. Boston closes at 97 lamps on February 19 and 98 on February 20. The 6000-cent refund posts February 22 and leaves 10000 cents net cash. |
| Post by event date or attribute to the booking cohort | Monthly query and late-refund test in `verify.py` | Moving refund 1 to March 1 adds 6000 cents to February cash and subtracts 6000 cents from March cash. Order 1042’s booked amount and February 20 stock stay fixed. The order cohort would still be February. |
| The day the customer’s segment changes belongs to the next interval | Join the facts to the stored `customer_key` or compare half-open intervals in `customer_history` | Order 1022 on January 22 is Retail. Order 1042 on February 11 is Wholesale. The historical Retail booking survives. |

When proposing a live schema change, check which legitimate operation it would prevent. For example, requiring `UNIQUE(order_id)` on shipments rejects parcel 10422 and breaks split fulfillment. Reproduce the constraint in a scratch fixture. The public data and test scripts are sufficient for the review.
