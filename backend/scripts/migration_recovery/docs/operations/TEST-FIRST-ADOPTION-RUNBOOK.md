# #197 — Increment 9: operator review and Test-first adoption gate

**Historical procedure (pre-adoption). Supabase Test adoption was executed on 2026-11-30, and the independent postflight passed. Do not rerun the Test adoption procedure. Production remains unmodified and separately gated.** The previous #197 rehearsals restored scoped backups and adopted canonical history in **disposable** PostgreSQL 17 containers. This runbook prepares evidence for an independently reviewed, separately approved live procedure; it does not contain a command to modify shared Drizzle journal records.

## Actual Test outcome (2026-11-30)

The approved one-time Test journal transaction ran from Git commit `7665d40ea03c2553779d09a5209a540aee4a07c4` with `commit_test_adoption.sql` SHA-256 `500d719e440f9026f01eb6c00ed4e4f896999eb88c19e3571bb4a03667239df1`. It committed exactly the two canonical markers (`1795000000000` and `1795000001000`) without replaying application DDL. The built-in postflight and an independent `verify_test_adoption.sql` run both passed. The committing SQL is **single-use** and must not be rerun against the adopted Test journal.

The earlier Test `public` archive was restored and adoption-rehearsed, and the offline evidence review and live rollback-only preview passed. A broader manual Test archive was checksummed and inspected but not fully restored; that limitation was explicitly accepted for the Test-only operation. Manual Test application smoke testing was subsequently confirmed; a fresh post-adoption schema/security export comparison is not recorded here. The commands below document the original *pre-adoption* workflow, not a new task list for Test.

## Safety prerequisites

1. Verify the exact Git commit, canonical SQL and snapshot files; freeze the migration history while adoption is being reviewed. Never rewrite a canonical migration after its history is adopted.
2. Verify the target database independently against Supabase project settings (project reference, endpoint/host, region, database role). A PostgreSQL IP address, `current_database() = postgres`, or a connection variable name **does not uniquely identify** a project. Do not copy connection URLs into tickets or logs.
3. Coordinate a short maintenance/change window and stop application deployments or schema changes during evidence collection and eventual reconciliation. Postgres transactional journal changes do not freeze concurrent application DDL or data writes.
4. Confirm a fresh, **independently restorable full recovery backup** or provider point-in-time recovery mechanism and its retention/restore access. The scoped `public`/`drizzle` rehearsal archives **are not a complete Supabase backup** (they omit managed schemas, roles, ACLs and extensions).
5. The evidence review below requires a local scoped archive with `chmod 600`, younger than 24 hours. Previous November 29 archives will eventually expire and should be recreated for an actual change window. Set `umask 077` before making a new archive.
6. Read-only preflight must match the pinned original historical state: Test `test_post0006` (no journal), Production `production_pre0006` (one historical `0000` record). If it no longer matches, STOP and investigate. The scripts do not automatically accept an already-adopted journal.

## Step A: repeat read-only live inspection

From the repository root, after independently verifying the connection target and exporting the URL in the shell:

```bash
psql "$TEST_DATABASE_URL" -X -v ON_ERROR_STOP=1 \
  -v expected_state=test_post0006 \
  -f backend/scripts/migration_recovery/preflight_live_target.sql

psql "$PRODUCTION_DATABASE_URL" -X -v ON_ERROR_STOP=1 \
  -v expected_state=production_pre0006 \
  -f backend/scripts/migration_recovery/preflight_live_target.sql
```

This queries database identity and invokes the existing fail-closed classifier; **all database transactions are read-only**. Compare endpoint identity against trusted Supabase configuration. The output is not itself proof that the intended Supabase project was targeted.

Export fresh schema-only dumps and journal inventories using the read-only commands in the earlier #197 investigation. Check both inventories and schema dumps with `plan_adoption.py`; do not reuse old evidence as if it were current.

## Step B: refresh the scoped archives

```bash
umask 077
mkdir -p "$HOME/sisukas-197-investigation/backups"
pg_dump "$TEST_DATABASE_URL" --format=custom --schema=public \
  --no-owner --no-acl \
  --file="$HOME/sisukas-197-investigation/backups/test-public.dump"
pg_dump "$PRODUCTION_DATABASE_URL" --format=custom \
  --schema=public --schema=drizzle --no-owner --no-acl \
  --file="$HOME/sisukas-197-investigation/backups/production-public-drizzle.dump"
chmod 600 "$HOME/sisukas-197-investigation/backups/"*.dump
```

Only use a trusted connection and approved sensitive-data handling. Check `pg_dump` exit codes, verify both dumps with `pg_restore --list`, and rerun `rehearse_restored_adoption.sh` on the refreshed archives. Existing data may change between acquisition and the eventual operation; this is **rehearsal evidence**, not a snapshot of the live database at adoption time.

## Step C: offline evidence gate

```bash
python3 backend/scripts/migration_recovery/review_adoption_evidence.py \
  --target test \
  --archive "$HOME/sisukas-197-investigation/backups/test-public.dump" \
  --test-schema "$HOME/sisukas-197-investigation/test/public-schema.sql" \
  --production-schema "$HOME/sisukas-197-investigation/production/public-schema.sql" \
  --test-inventory "$HOME/sisukas-197-investigation/test/inventory.txt" \
  --production-inventory "$HOME/sisukas-197-investigation/production/inventory.txt" \
  --migration-0006 backend/drizzle/sql/0006_account_provider_identity_unique.sql
```

Repeat with `--target production` and the Production archive **for evidence review only**; Production operations remain independently gated under #218. The gate checks hashes, pinned schema and historical journal evidence, archive age/permissions, custom format, scope, and expected table-data coverage. It prints a digest, not data. It **does not open a database** and cannot prove URL identity, fresh live state, live RLS behavior, or a full backup.

## Historical Test-only change review (subsequently implemented and executed)

Before implementing any live writer, review a one-time transaction that (a) acquires an exclusive operator lock, (b) repeats the historical-state and canonical checksum checks in the *same* transaction, (c) creates the Drizzle journal in Test and inserts **only** the two already-applied canonical marker hashes/timestamps, and (d) verifies the rows before COMMIT. It must not replay schema DDL, issue `drizzle-kit push`, or use the disposable restore script against a shared database. The approved operation must use a separate human-confirmed target-identity mechanism and distinct least-privilege credentials.

After any approved future Test change: inspect the journal, confirm the provider index and 41 policies / 11 RLS tables / active-plan trigger, run application authentication/plan/calendar smoke tests, compare pre/post schema and grants, and observe error logs. **Never invoke `db:migrate` against Production** while `0001_provider_identity` remains pending under #218.

## Failure and rollback decisions

- **Preflight fails / target identity uncertain / backup not restorable:** do not begin any journal changes.
- **Transactional operation fails before COMMIT:** ROLLBACK and inspect journal/state; do not retry blindly.
- **Connection is lost during COMMIT:** outcome is unknown. Reconnect read-only, inspect journal and schema; neither blindly replay nor blindly delete rows.
- **Post-COMMIT discrepancy:** pause deployments and application schema changes. A reviewed journal-only reversal may be feasible if *no subsequent migrations have executed* and the exact marker IDs/hashes and DB state are verified. Deleting migration records without checking this can cause Drizzle to rerun destructive DDL. Otherwise use the separately verified full recovery/PITR plan with an explicit data-loss window and recovery operator.
- **Production:** journal adoption (baseline only) and #218's provider-identity migration are separate authorizations with separate postconditions and rollback planning.

## Stop/approval gate

No live journal write until the reviewer has documented: Git SHA, expected target project identity, verified recovery backup/PITR, latest SQL inventory and schema diff, local restore/adoption rehearsal, validated marker hashes, maintenance window, authorized operator, smoke-test owner and a tested recovery route. **This increment cannot approve itself.**
