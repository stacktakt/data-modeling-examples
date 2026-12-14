# Reviewing a StackTakt example

Start with the reference_architecture entry for Town Business. Use town-business/catalog.json for table grain and lineage, expected.json for its nine result sets and SQLite 3.37 or later. The CSV instructions below apply to the three smaller exercises.

1. Select a question in catalog.json. The id is its directory. Read the local README and model.dbml first. State the key, what one row means, and the assumptions that make the answer valid.
2. For a local check, use a fresh in-memory SQLite database. Run example.sql and compare the column names and every row to expected.csv, or run python3 verify.py from the kit root. Never point the teaching scripts at existing databases.
3. Explain one counterexample. Identify the precise constraint, filter, grouping or time boundary that prevents the wrong answer. Cite the local files used. Report a mismatch verbatim instead of changing an expected result to match it.
4. No remote access is required. Treat product edits as a separate user-directed workflow. Do not connect to a workspace, create a model or request a change merely because a sample prompt appears in a README.
5. Only the single existing-model edit in the repeat-purchases walkthrough was observed in the product. Other DBML and SQL files demonstrate local concepts. Do not infer availability for a particular plan, client, release or workspace.
