# Which subscription rate applies at midnight?

One subscription changes from $20 to $30 at exactly midnight UTC. A second subscription on the same account stays at $5. The account’s monthly rate changes from **$25 to $35**. An inclusive end time would count both rates at midnight and report $55.

Use a period that includes its start and excludes its end. A missing end means the rate remains active.

```sql
starts_at <= as_of AND (ends_at IS NULL OR as_of < ends_at)
```

## Check the boundary

[The design](model.dbml) separates accounts, subscriptions and rate history. For each timestamp, the [query](example.sql) finds active periods and totals them by account. It keeps accounts with no active subscription.

| Account | Sep 30 at 23:59:59 UTC | Oct 1 at 00:00:00 UTC |
| --- | ---: | ---: |
| 1 · upgrade and add-on | $25 | $35 |
| 2 · cancellation | $15 | $0 |
| 3 · future start | $0 | $0 |
| 4 · no subscriptions | $0 | $0 |

The [expected CSV](expected.csv) stores cents. This is a snapshot of monthly rates in one currency. It excludes proration, cash collections and invoice timing. All timestamps use one fixed-width UTC format.

## Find bad source rows

A foreign key cannot prevent overlapping periods. Run [audit.sql](audit.sql) after loading the fixture. Expect zero issues. For example, from the kit root in an in-memory SQLite session:

```sql
.read subscription-snapshot/example.sql
.read subscription-snapshot/audit.sql
INSERT INTO rate_periods VALUES (6,11,'2026-11-01 00:00:00',NULL,2000);
.read subscription-snapshot/audit.sql
```

The second audit reports overlapping periods 2 and 6 for subscription 11. Stop and resolve the source history before reporting. These exercises run locally.

## Ask an assistant

> Given the supplied schema, explain why two active subscriptions on one account are valid but two active rates on one subscription are a problem. Identify the exact test that allows adjacent intervals and catches overlapping ones.
