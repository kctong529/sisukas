# #197 — One-time Test journal adoption (review candidate)

**Status (2026-11-30): Test-only journal adoption completed and independently verified. Do not rerun this one-time script against Test. Production remains out of scope.** The script `commit_test_adoption.sql` *does commit* journal changes, unlike the rollback-only preview. Do not copy it into an automatic migration pipeline or use the normal `db:migrate` command against Supabase.

## Executed change record

- **Repository commit:** `7665d40ea03c2553779d09a5209a540aee4a07c4`.
- **Reviewed SQL SHA-256:** `500d719e440f9026f01eb6c00ed4e4f896999eb88c19e3571bb4a03667239df1`.
- **Result:** `COMMIT` succeeded; exactly two pinned canonical journal rows created; independent postflight passed (12 tables, 41 policies, 11 RLS tables). No application migration DDL was replayed.
- **Backup exception:** Scoped archive restored and rehearsed; broader manual archive checksum and TOC verified but full recovery not restore-tested. Exception explicitly accepted for the Test change.
- **Outstanding:** A fresh before/after schema/security export comparison is not recorded here. Post-commit backend health and manual Test application smoke were subsequently confirmed. Production remains unchanged and #218 independently gated.

## What the SQL changes

Inside a single transaction it verifies PostgreSQL 17, the independently supplied expected database/role/server address, absence of the Drizzle journal, the 12-table/41-policy/11-RLS surface, the post-0006 provider identity index, and the active-plan trigger and index. It takes the #197 advisory transaction lock, creates only `drizzle` and `drizzle.__drizzle_migrations`, and inserts exactly the pinned `0000` and `0001` records. It verifies those records **before committing** and then runs `verify_test_adoption.sql` as a separate read-only postflight.

Identity checks against database/role/server address are **not sufficient proof of the Supabase project**. They are supplemental guardrails, not a substitute for independently reviewing the target project ref, direct connection endpoint, operator role, and intended environment in the trusted Supabase dashboard. The advisory lock only serializes cooperating recovery operations; coordinate a maintenance/change freeze with other migration operators. Never use an ambiguous proxy or database tunnel without independently establishing its destination.

## Validation (safe to run)

```bash
python3 -m unittest discover -s backend/tests/migration_recovery -v
bash backend/tests/migration_recovery/docker/test_disposable_test_commit.sh
```

The Docker integration test operates with a disposable PostgreSQL 17 container without persistent volumes or host port exposure. It runs the actual committing SQL **only there**, rejects wrong approval and database identity, verifies postflight and public-data fingerprints, and rejects a second adoption attempt.

## Historical shared Test approval gate (already completed; not an execution instruction)

Before any shared Test write, require all of the following reviewed together:

1. A recorded, explicit approval for **Test journal adoption only**, with the exact script checksum and repository commit.
2. An independently verified Supabase Test project identity, direct connection host, database name, database role and server address captured from a fresh read-only inspection. No Production connection string in the process environment.
3. Fresh scoped archive with private permissions; verified scoped restore plus adoption rehearsal from that archive; an independent **full** backup/PITR recovery route that includes Supabase-managed state.
4. A change freeze, release owner, planned maintenance window, and a rollback decision-maker.
5. A passing fresh `preflight_live_target.sql`, `review_adoption_evidence.py`, canonical manifest verification, and `preview_test_adoption_rollback.sql` after the backup was taken.
6. Confirmation the current live database still matches the expected `test_post0006` state and no journal exists. This must occur immediately before any proposed commit transaction.

Once an approved operator procedure is formally authorized, it must supply `test_adoption_approval=COMMIT_SISUKAS_197_TEST_ONLY` plus `expected_database`, `expected_role`, and `expected_server_address` from *trusted verified evidence*. Never infer these values from connection-variable names alone. The approval token is an intentional-action guard, **not an authorization secret**.

**No executable shared-DB command is included in this runbook.** A separate change record should document the verified target and explicit permission before constructing an operator-specific invocation.

## Outcome / rollback handling

- Before `COMMIT`, any SQL error causes transaction abort. If the connection drops, verify the journal read-only; do not assume the transaction outcome.
- If the connection drops at `COMMIT`, the result is **ambiguous**: rerun `verify_test_adoption.sql` and inspect the journal read-only, before taking any action. Never blindly retry.
- If postflight fails, treat the committed outcome as potentially complete but inconsistent; freeze migrations and investigate. Do **not** automatically delete marker rows or rerun canonical DDL.
- Verify exact journal hashes and timestamps, grants/RLS inventory, schema-only diff and application smoke tests; compare fresh application-data fingerprints where feasible.
- The scoped `public`/`drizzle` archive is not a complete Supabase disaster-recovery backup. A full restore/PITR decision is a separate operator-approved action.

Production remains untouched. `0001_provider_identity` is still pending there and controlled by #218.
