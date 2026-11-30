# #197 — Increment 10: Test-only rollback preview

**Status: rehearsal only. No shared journal writes are authorized.** The new SQL is an intentionally non-committing preview. It creates a temporary Drizzle journal and the two canonical markers within a PostgreSQL transaction, checks them, unconditionally rolls back, and checks that no journal remains. It **does not** provide a commit mode or approve live adoption.

## Why this is not the final adoption tool

The existing Supabase Test database has the provider identity index from standalone `0006` but no Drizzle journal. This preview verifies that a transaction could create the canonical journal structure and record both already-applied migrations, then rolls everything back. The migration SQL is not replayed. Production is excluded entirely and `0001_provider_identity` remains controlled by #218.

Even an uncommitted DDL transaction obtains locks and can briefly affect a live database. **Do not point this script at Supabase until an operator has verified the project identity, backed up the database, scheduled the operation, and separately approved a rollback-only trial.** Only run the disposable test by default.

## Test in disposable PostgreSQL first

```bash
python3 -m unittest discover -s backend/tests/migration_recovery -v
bash backend/tests/migration_recovery/docker/test_disposable_test_rollback_preview.sh
```

The disposable harness creates a fresh `postgres:17` container without host ports or persistent volumes. It applies the canonical baseline and provider index, verifies the Test state, runs the preview, checks that the original state remains, and verifies rejection of incorrect identity, incorrect token, and an existing journal.

## Optional rollback-only trial against shared Test — *requires separate operator approval*

**Do not run the following merely because the disposable test passed.** Revisit `TEST-FIRST-ADOPTION-RUNBOOK.md`, refresh the scoped backup (and ensure an independent full recovery/PITR route), repeat the live read-only preflight, and check the target against the trusted Supabase Test project dashboard.

Once independently approved, supply explicit expected connection properties from that trusted verification, not values guessed from a database variable name. For example:

```bash
# Values must be verified against trusted Supabase project settings AND
# a separate read-only inspection; placeholder values are NOT executable.
# psql "$TEST_DATABASE_URL" -X -v ON_ERROR_STOP=1 \
#   -v rollback_preview_test=YES_TEST_ROLLBACK_ONLY \
#   -v expected_database='<verified-db-name>' \
#   -v expected_role='<verified-role>' \
#   -v expected_server_address='<verified-server-IP>' \
#   -f backend/scripts/migration_recovery/preview_test_adoption_rollback.sql
```

`current_database`, `current_user`, and server IP are **not independently sufficient to identify a Supabase project**. Server IPs may also change, so identity mismatches must cause a stop, never an automatic fallback. The SQL has no commit path. It must not be used through a transaction-pooling endpoint that interferes with session semantics.

## Verification and stop conditions

- Successful preview prints both `PASS #197` notices and leaves `drizzle.__drizzle_migrations` **absent**.
- Unexpected journal, provider index, RLS policy count, plan trigger, database identity, or approval token causes an error; PostgreSQL abandons the current transaction when the `psql` session closes.
- On error or interrupted connection, independently rerun the **read-only** historical-state classifier. Never assume a network failure proves rollback succeeded.
- The preview obtains an advisory transaction lock, which only coordinates with other processes using the same advisory key; it does not prevent independent schema migrations. Coordinate a change freeze.
- Historical schema and all application data remain unchanged by a successful rollback preview, but schema comparisons and smoke tests are still required before any eventual real adoption.
- **There is no production procedure and no journal commit operation in this increment.**

## Next

After disposable validation and independent Test approval, review a separate one-time Test journal adoption implementation and post-adoption verification plan. Do not copy this preview SQL and replace `ROLLBACK` with a commit without new review and tests.
