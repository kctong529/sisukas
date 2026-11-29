# #197: migration baseline investigation (offline preflight)

**Status: investigation tool, not a finished migration or baseline-adoption mechanism.**

The November 29, 2026 investigation found:

- Test and Production have the same public schema except that Test has the `account_provider_identity_unique` index (standalone `0006`), while Production does not.
- Test has no `drizzle.__drizzle_migrations` table; Production has one `0000` record.
- Local journal/snapshots describe generated `0000_daffy_salo` and `0001_illegal_the_fallen`, but neither original generated SQL file is available.
- Custom scripts `backend/drizzle/sql/0001..0006` are **not** represented by the incomplete generated journal.

## Run the offline schema preflight

From the application repository root, against previously collected **schema-only** dumps:

```sh
python3 backend/scripts/migration_recovery/compare_baseline.py \
  --test "$HOME/sisukas-197-investigation/test/public-schema.sql" \
  --production "$HOME/sisukas-197-investigation/production/public-schema.sql"
```

This program never connects to a database. It removes only the random `pg_dump` `\\restrict` / `\\unrestrict` tokens, then verifies that removing the **exact** expected `0006` index from Test results in byte-for-byte identical SQL to Production. Unexpected schema drift or a changed index definition fails closed.

After a passing comparison, optionally generate a **candidate** from the Production dump **outside the repository**:

```sh
python3 backend/scripts/migration_recovery/compare_baseline.py \
  --test "$HOME/sisukas-197-investigation/test/public-schema.sql" \
  --production "$HOME/sisukas-197-investigation/production/public-schema.sql" \
  --candidate "$HOME/sisukas-197-investigation/comparison/production-baseline-CANDIDATE.sql"
```

The tool refuses to overwrite an existing candidate and creates it with private permissions. **Never apply this candidate to Test or Production**. It is the captured pre-`0006` *public schema*, not a verified Drizzle-generated migration. It omits privileges (`--no-privileges`) and can reference Supabase roles/extensions/functions requiring special local setup. It must not be added directly to `backend/drizzle` as a migration.

## Test this tool

```sh
python3 -m unittest discover -s backend/tests/migration_recovery -v
```

No node modules or DB are needed. Python 3.10+ is required.

## Before designing actual migrations / adoption

1. Review the candidate against `src/db/schema.ts`, both historical snapshots, and all custom SQL, especially RLS/grants/triggers and PG extension dependencies.
2. Restore the **pre-v0.9.0 backup only into an isolated PostgreSQL 17 database** and compare it with the current candidate. This is separate from fresh bootstrap validation.
3. Decide and document the exact future Drizzle migration format under pinned `drizzle-kit` / `drizzle-orm` versions; Drizzle 0.x and v1 migration metadata differ.
4. Prove an empty PostgreSQL 17 database can be provisioned from versioned SQL **including** roles/extensions/grants/RLS; compare its final schema with Test/Production expectations.
5. Simulate both historical adoption cases on disposable copies: missing journal (Test) and `0000`-only journal (Production). Determine how to record *new* baseline adoption with separately verified SQL/hashes; **never fabricate records for lost historical migrations**.
6. Treat `0006` as a separately authorized Production change under #218. Test must not replay it; Production must not receive it during baseline adoption.
7. Introduce the final version-controlled migration chain, guarded execution command, failure recovery plan and deployment documentation only after these tests succeed.

Until then, do **not** run `db:migrate`, `db:push`, or manually insert into `drizzle.__drizzle_migrations` on shared databases.
