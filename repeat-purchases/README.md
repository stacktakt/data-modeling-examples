# Does a returned order still count toward repeat purchases?

At Town Business, **a partial refund leaves the order in the count**. A full refund removes it. This fictional shop considers two distinct qualifying orders enough to make someone a repeat customer.

Start with [before.dbml](before.dbml). The primary key tells us that one row represents one order. It says nothing about refunds. Consider the [one-column edit](model.dbml).

```dbml
fully_refunded_at timestamp
```

Record the instant the full amount was refunded. Leave it empty after a partial refund. A return by itself does not establish the refund amount.

## Predict the count

| Customer | Situation | Qualifying orders | Repeat customer |
| --- | --- | ---: | --- |
| 1 | Two paid orders | 2 | Yes |
| 2 | Two paid, one fully refunded | 1 | No |
| 3 | Two paid, one partly refunded | 2 | Yes |
| 4 | Only order fully refunded | 0 | No |
| 5 | No orders | 0 | No |

Run [example.sql](example.sql) in an empty SQLite database and check [expected.csv](expected.csv). A left join keeps customers without orders. Counting order IDs skips the empty join row. A condition inside the count preserves customers whose orders were all fully refunded.

Every order here was paid in a single currency. The source must supply reliable, current refund state. Resolve conflicting event versions before counting. A missing refund timestamp cannot distinguish missing source data from a genuine partial refund.

## Review the edit in StackTakt

In an editable, isolated test workspace, create a blank model named **Town Business Orders**. Keep the suggested database name, paste [the starting design](before.dbml) into DBML view, and save. Record the displayed revision. Creating the blank model may already have created one revision.

Use the [Claude setup guide](https://stacktakt.com/docs/getting-started/connect-an-ai-agent/). Confirm the workspace and grant. Ask Claude to read the model first.

> Find the saved design Town Business Orders in the selected workspace. Report its revision, both primary keys and the direction of the customer relationship. Stop if the name is ambiguous or missing. Read only.

Expect orders.customer_id to point to customers.customer_id. With Read only, stop here. A proposal requires Read and propose and edit access. If reconnecting, confirm the scope and repeat the read.

> On that exact saved revision, propose only orders.fully_refunded_at as a nullable timestamp. It records when an order became fully refunded and stays empty for partial refunds. Preserve both keys and the relationship. Stop on changed revision or missing access. Link me to the model for review. Do not create a second model or change live data.

In **Review agent edits**, verify one added column, no removals or other changes, and nulls allowed. A reviewer decides whether to accept. After acceptance, reopen the same model and compare it with the starting revision. Disconnect a disposable test grant through **API keys → MCP connectors**.

## What was observed

A supervised Claude web run on December 13, 2026 used an existing Free workspace. The blank design was revision 1, the two-table model revision 2 and the human-accepted edit revision 3. The saved version stayed at 2 while the proposal was pending. A subsequent read-only grant refused a proposal. After disconnect, Claude required reconnection. The compact DBML here describes the structure and omits the explanatory note stored in the reviewed model. SQLite ran separately. No source data was used.
