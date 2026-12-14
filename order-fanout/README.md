# Why did a join double the bill?

Order 1 contains two $6 lines. The customer paid $5 and then $7. The bill and captured payments are each **$12**, so the balance should be zero. A direct join on the shared order ID makes four rows.

| Line | Line amount | Payment | Payment amount |
| --- | ---: | --- | ---: |
| 11 | $6 | 101 | $5 |
| 11 | $6 | 102 | $7 |
| 12 | $6 | 101 | $5 |
| 12 | $6 | 102 | $7 |

Summing either amount now gives $24. Summing distinct line amounts gives $6 because two legitimate lines have the same price.

## Reproduce it

From the examples root, open SQLite with a temporary database.

```sh
sqlite3 :memory:
```

Load the fixture and correct query with `.read order-fanout/example.sql`. Then run this deliberately incorrect calculation against the same fixture.

```sql
SELECT COUNT(*) AS joined_rows,
       SUM(l.amount_cents) AS inflated_cents,
       SUM(DISTINCT l.amount_cents) AS understated_cents
FROM order_lines AS l JOIN payments AS p USING (order_id)
WHERE l.order_id = 1;
```

Expect four rows, 2400 cents and 600 cents. Review the [DBML relationships](model.dbml). Each child table has multiple rows per order. In the [correct query](example.sql), each child first becomes one row per order. Join those totals to the orders, retaining unpaid orders. Count only captured payments. The [expected output](expected.csv) also includes a failed attempt, an unpaid order and a 50-cent overpayment.

The exercise uses one currency and integer cents. It excludes tax, discounts and refunds. This is a local teaching model.

## Ask an assistant

> Read model.dbml. Predict the row count for an order with three lines and two payments after a direct inner join. Show how to preserve one row per order even if no payment succeeds. Explain why equal amounts are a bad way to identify duplicates.
