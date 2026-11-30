# #197 — Test journal post-adoption acceptance

**Status (2026-11-30): live Test adoption completed. The automatic and independent read-only postflight both passed. Manual Test application smoke testing was subsequently confirmed; a fresh before/after schema/security export comparison is not recorded here.** Production is excluded entirely and `0001_provider_identity` remains tied to #218.

## Recorded Test acceptance result

The 2026-11-30 Test journal contains exactly two rows with timestamps `1795000000000` and `1795000001000`, matching the pinned baseline and provider-identity hashes. `verify_test_adoption.sql` passed independently after the committed transaction, confirming 12 application tables, 41 RLS policies and 11 RLS-enabled tables. This SQL result provides **structural verification**, not a full database restore or by itself an end-to-end application test. Manual application smoke testing was separately confirmed after adoption.

## Why a separate postflight

The rollback preview validates that journal DDL can be rolled back. The restored-backup rehearsal validates candidate adoption on private copies. Neither gives an independent, fail-closed **post-commit** acceptance check that a future Test operator can run after a separately approved journal transaction.

`verify_test_adoption.sql` runs inside a read-only transaction. It refuses a missing or unexpected journal; it requires exactly two canonical records with the pinned hashes and timestamps, the post-0006 provider identity index, all 12 application tables, 41 RLS policies and 11 RLS-enabled tables, and the active-plan trigger and index.

This verifies *database structure and canonical history*, not application health, complete Supabase authorization behavior, or unchanged application data. Data preservation must be checked separately through before/after fingerprints or trusted backups; the disposable harness checks the full public-data digest.

## Disposable integration test

```bash
python3 -m unittest discover -s backend/tests/migration_recovery -v
bash backend/tests/migration_recovery/docker/test_disposable_test_post_adoption.sh
```

The harness launches its own `postgres:17` container without host ports or persistent volumes and clears external connection variables. It intentionally commits **fixture** journal markers only in the disposable database, verifies postflight twice, compares the full application-data digest, and exercises missing-marker and hash-corruption rejection cases. It removes the container even on failure. This does not constitute a live Test adoption approval.

## Read-only checks after separately authorized Test adoption

An operator must first independently verify the Supabase Test project endpoint and role against trusted project settings, confirm a fresh verified recovery point, apply the separate approved adoption procedure, and retain an audit record. Then (and only then) the read-only postflight can be run:

```bash
psql "$TEST_DATABASE_URL" -X -v ON_ERROR_STOP=1 \
  -f backend/scripts/migration_recovery/verify_test_adoption.sql
```

Also rerun the security inventory, inspect a fresh schema-only dump, compare application-data evidence from before/after adoption, and perform application smoke tests. The verifier is **not** a substitute for project-identity verification; any PostgreSQL database with the same shape can pass it.

## Stop conditions and recovery

If the journal is missing or a hash differs, **do not** try `npm run db:migrate`, `db:push`, or manually insert/delete rows as an automatic repair. Record the error, pause releases, and investigate the actual commit outcome read-only. If connectivity fails during commit, status is unknown until independently verified. Recover using a reviewed journal-specific plan or an independently verified full restore/PITR route; scoped `public` backups are not full Supabase disaster recovery.
