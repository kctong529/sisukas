# #197 — Historical journal state validation (Increment 3)

This increment exercises the **two observed historical states** in an ephemeral `postgres:17` container. It **does not adopt a baseline or modify migration records in Test or Production**. The production-style journal fixture exists only inside the Docker container. Original generated migrations `0000` and `0001` are still missing.

## Run

From the application repository root, after applying the previous #197 increments:

```sh
python3 -m unittest discover -s backend/tests/migration_recovery -v
bash backend/tests/migration_recovery/docker/test_disposable_historical_states.sh \
  "$HOME/sisukas-197-investigation/comparison/production-baseline-CANDIDATE.sql"
```

The script starts a container without host ports or persistent volumes and removes it on exit. It first provisions the pre-`0006` Production candidate using the existing disposable prerequisite fixture; then:

1. Creates **fixture-only** Drizzle journal containing exactly the observed Production `0000` record (timestamp and hash from the November 2026 read-only inventory). The read-only classifier must **accept** `production_pre0006` and **reject** `test_post0006`.
2. Removes that fixture journal, applies the real standalone `0006` in Docker, and checks the index and duplicate ownership behavior. The classifier must **accept** `test_post0006` and **reject** `production_pre0006`.
3. Recreates a contradictory journal on the post-`0006` schema. The classifier must reject the Test state rather than silently accepting contradictory metadata.

The classifier uses a read-only transaction and checks key structures, expected schema policy counts, index definitions and journal state. Its schema checks are **not a substitute for complete structural comparison** against a current source-of-truth dump. Only run it after the offline baseline comparator reports no unexpected drift.

## Boundaries

- **No adoption command yet.** The classifier is diagnostic only; it performs no migration journal modifications.
- The synthetic historical journal exists **only in Docker**. Never execute `disposable_production_journal.sql` against either Supabase database.
- The original generated SQL for `0000`/`0001` is unavailable; the recovered snapshots and journal metadata are historical evidence, not an executable migration sequence.
- Actual Drizzle migrator continuation remains unverified. Next, design and test a versioned *future* migration boundary and safe transition protocol without inventing original hashes or replaying existing schema DDL.
- The pre-`0006` Production state must be preserved until #218's separate approval of the provider identity index rollout.
- The preflight uses constants from the November 2026 inventory. If intentional schema changes happen, update the reviewed specification and tests rather than weakening checks to auto-accept drift.
