# StackTakt data modeling examples

## [Town Business · One order, two shipments](town-business/README.md)

Order 1042 looks balanced. Both sides of the invoice say $320. The customer paid $160. Follow two payments, two parcels and a returned lamp to see how the join went wrong and why inventory and cash change on different days.

[Explore the interactive model](https://stacktakt.com/examples/town-business/) · [Read the DBML](town-business/model.dbml) · [Run the SQLite script](town-business/example.sql) · [Download the offline kit](https://stacktakt.com/examples/town-business/town-business.zip)

The model connects 25 operational tables to a nine-table warehouse. Trace 42 relationships, reconcile 120 synthetic orders and try breaking the [22 audit rules](town-business/checks.sql). The [data dictionary](town-business/catalog.json) records what each row means. Compare the [nine queries](town-business/queries.sql) with their [expected results](town-business/expected.json).

```sh
sqlite3 -bail -header -column :memory: < town-business/example.sql
```

Use SQLite 3.37 or later. The examples run locally without an account.

## Learn and teach with Town Business

- [SQL challenge and schema audit](https://stacktakt.com/examples/sql-challenge/) runs SQLite in the browser. Reconcile order 1042, inspect foreign keys and check a proposed grain.
- [Classroom exercises](town-business/teaching/README.md) include a lesson plan, expected outputs and a local verifier.
- [Data Architecture Review skill](skills/data-architecture-review/SKILL.md) helps an assistant review artifacts with reproducible tests.

## Four smaller exercises

Each exercise starts with a question that a schema alone cannot answer. Start with a DBML diagram, predict the outcome, then check your reasoning against synthetic data in SQLite. No account, warehouse or network access required.

| Question | Design choice | Check |
| --- | --- | --- |
| [Does a returned order still count?](repeat-purchases/README.md) | Distinguish a return from a full refund | Compare two versions of a two-table model |
| [Why did a join double the bill?](order-fanout/README.md) | Aggregate each child table before joining | Show how a $12 bill becomes $24 or $6 |
| [Which subscription rate applies at midnight?](subscription-snapshot/README.md) | Use an exclusive end time | Check two snapshots and flag overlaps |
| [Can a correct trip report hide a missing foreign key?](trip-roles/README.md) | Join stations once per role | Drop each reference and try an invalid trip |

### Run a smaller exercise

From this directory, use the SQLite command line. Each command creates a new, private database in memory. Substitute any of the four folder names.

```sh
sqlite3 -header -csv :memory: < order-fanout/example.sql
```

Compare the results with [expected.csv](order-fanout/expected.csv). For a complete check of the reference model and all four exercises, use Python 3.9 or newer linked to SQLite 3.37 or later.

```sh
python3 verify.py
```

The [reference tests](town-business/verify.py) check the warehouse refresh, rollback, constraints, audit failures and generated files. The smaller exercises compare all 20 output rows and match each model’s column order, types, primary keys, nullability and foreign keys to SQLite. They also test a duplicate order, a late refund, join multiplication, invalid rate periods and missing station references. The reader in [verify.py](verify.py) handles only the small DBML subset used here. A passing result does not guarantee import compatibility with every DBML editor.

## Save a two-table model

[Start free in StackTakt](https://app.stacktakt.com/login?intent=signup&utm_source=github&utm_campaign=dbml), create a blank data model and paste [the customers and orders DBML](repeat-purchases/before.dbml) into DBML view. Save it and check that `orders.customer_id` points to `customers.customer_id`.

## Try an agent review

Open the [existing-model walkthrough](repeat-purchases/README.md#review-the-edit-in-stacktakt) or the [StackTakt connection guide](https://stacktakt.com/docs/getting-started/connect-an-ai-agent/). Agent access is in preview. A saved design describes structure. The local queries demonstrate business rules separately.

For assistants, [catalog.json](catalog.json) lists the questions, directories, row counts and scope of the evidence. [AGENTS.md](AGENTS.md) describes a reproducible local review.

### Optional DBML parser check

When Node.js and `@dbml/core` are available, run `node check-dbml.cjs` from the root of this kit. This checks grammar independently of the SQLite tests. Only the repeat-purchase design change was tested in the product.

## Reuse the examples

Use the [MIT-licensed files](LICENSE) in this repository in a lesson, test or project. Keep the copyright and permission notice with your copy. The license covers the files in this repository only.

Browse the [hosted lessons](https://stacktakt.com/docs/getting-started/data-modeling-examples/) or read the [guide to the remote MCP server](https://stacktakt.com/docs/getting-started/connect-an-ai-agent/). The [registry metadata](server.json) describes the hosted service. The service requires separate authorization. No credentials or network connection are needed to run the examples.

For more worked examples and warehouse launch updates, [follow StackTakt on LinkedIn](https://www.linkedin.com/company/stacktakt/).
