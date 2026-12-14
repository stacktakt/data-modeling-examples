# Can the trip report still look right after losing a foreign key?

Harbor and Museum have three bike trips between them, including a ride that ends where it started. In the [model](model.dbml), each station has one row keyed by `station_id`. Each completed ride has one row keyed by `trip_id`. Both endpoints must be known. A rider can return to the pickup station.

Run the [fixture and query](example.sql) from the repository root in a fresh database.

```sh
sqlite3 -bail -header -csv :memory: < trip-roles/example.sql
```

Compare the [expected rows](expected.csv).

| trip_id | pickup | dropoff |
| ---: | --- | --- |
| 11 | Harbor | Museum |
| 12 | Museum | Harbor |
| 13 | Harbor | Harbor |

The query joins stations twice. If both joins use `pickup_id`, trip 13 still looks right. Trips 11 and 12 expose the mistake.

## What happens on the next write?

Open `sqlite3 :memory:` from the root and enter `.read trip-roles/example.sql`. Then run the following statements in that session.

```sql
SELECT "from", "table", "to"
FROM pragma_foreign_key_list('trips')
ORDER BY "from";

INSERT INTO trips VALUES (14, 1, 99);
```

Look for two rows, `dropoff_id` and `pickup_id`, each pointing to `stations.station_id`. The insert should fail with `FOREIGN KEY constraint failed`. The script enables enforcement on this connection.

Now remove only the `REFERENCES stations(station_id)` clause from `dropoff_id` in a temporary copy. Load that copy in a fresh in-memory session and repeat the check. All three original names still match. Only the pickup reference remains, and the insert succeeds. Run the report again. The inner join silently drops trip 14 because station 99 has no match.

Run `python3 -B verify.py` from the root to test both missing-reference cases. When comparing two diagrams, list each child column and its parent column. Counting table pairs would give one pair in every version.

[Back to the exercises](../README.md) · [MIT license](../LICENSE)
