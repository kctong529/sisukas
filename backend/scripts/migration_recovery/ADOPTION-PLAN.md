# #197 — Pinned baseline and offline adoption plan (Increment 4A)

**This is an offline planning checkpoint, not a journal-repair script or a production migration.** Nothing in this increment connects to a database. The reference schema file is deliberately marked `CANDIDATE ONLY` and lives outside `backend/drizzle/` to prevent it being loaded by `drizzle-kit migrate`.

## Why a new chain needs care

- The historical Drizzle Kit 0.x journal lists `0000_daffy_salo` and `0001_illegal_the_fallen`, but neither original generated SQL file is available. The recovered snapshots are historical artifacts, not executable migrations.
- Supabase Test has the post-0006 schema with no `drizzle.__drizzle_migrations` table.
- Supabase Production has the pre-0006 schema with a single historical `0000` journal entry.
- In the installed Drizzle ORM 0.45.x family, legacy PostgreSQL migration continuation is timestamp-watermark based. An adopted baseline marker with an inappropriate `created_at` can skip a future migration. Therefore **do not insert journal rows or run `db:migrate` against shared databases** until the exact migration version and behavior have passed isolated end-to-end tests.

## Review-only source-of-truth

`reference/production_pre0006.sql` pins the operator-reviewed `pg_dump --schema-only --schema=public --no-owner --no-privileges` baseline captured in the initial #197 investigation. It is not a complete fresh Supabase provisioning recipe; the dedicated disposable fixture supplies its `auth.uid()`/`authenticated` prerequisites and the dump omits grants.

`plan_adoption.py` checks SHA-256 of both the pinned reference and the existing standalone `0006` SQL, compares Test and Production dumps using the existing `compare_baseline.py`, and classifies both read-only inventories. It emits JSON containing **no SQL commands** and explicitly refuses to authorize journal writes or applying `0006` in Production.

## Run (repository root)

```bash
python3 -m unittest discover -s backend/tests/migration_recovery -v

python3 backend/scripts/migration_recovery/plan_adoption.py \
  --test-schema "$HOME/sisukas-197-investigation/test/public-schema.sql" \
  --production-schema "$HOME/sisukas-197-investigation/production/public-schema.sql" \
  --test-inventory "$HOME/sisukas-197-investigation/test/inventory.txt" \
  --production-inventory "$HOME/sisukas-197-investigation/production/inventory.txt" \
  --migration-0006 backend/drizzle/sql/0006_account_provider_identity_unique.sql
```

Expected flags in the JSON: `journal_mutations_authorized: false`, `production_0006_authorized: false`. If you regenerated either dump or changed `0006`, the tool intentionally stops; review the new state before modifying the pins. Keep the raw inventories and database backups private.

## Next: finish Increment 4B using only disposable databases

1. Pin and install the exact versions in `backend/package-lock.json` (`drizzle-kit` 0.31.x and `drizzle-orm` 0.45.4), never upgrade them as part of recovery.
2. In disposable copies of both historical states, test a **new canonical Drizzle journal/migration folder strategy** and its effect on `db:migrate` (including fresh provisioning and one new no-op or benign migration). Check actual journal rows and schema after *two* migrator invocations.
3. Test that mismatched hash/timestamps and unexpected DDL fail rather than silently skipping migrations. Explicitly document the transition from historical journal entries without claiming the missing original SQL has been reconstructed.
4. Review the full Supabase-specific provisioning prerequisites, grants and RLS (beyond the minimal test fixture).
5. Only after these tests, design a reviewed Test/Production adoption runbook with verified backup/restore and operator signoff. Applying `0006` in Production remains under #218.

Never use `drizzle-kit push`, generated migrations, or direct journal updates to reconcile live databases during this investigation.
