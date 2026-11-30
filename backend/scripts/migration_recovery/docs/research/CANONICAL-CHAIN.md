# #197 canonical chain — disposable validation only

## Boundaries

- `backend/drizzle/migrations/` is the proposed new **canonical** Drizzle 0.x migration directory.
- `backend/drizzle/sql/0006_account_provider_identity_unique.sql` remains the historical standalone DDL record.
- `backend/drizzle/meta/` recovered snapshots are **not** the canonical metadata and must not be merged into this directory.
- `backend/drizzle.config.cjs` and existing `db:migrate`/`db:generate` scripts are **not changed** in this increment. Their existing configuration is not safe for the new canonical chain yet.
- The new journal has **two entries, no disposable probe**. Timestamps 1795000000000 and 1795000001000 (November 18, 2026) are behind the current clock, and later than the recovered historical 0000/0001 timestamps.
- The baseline reproduces the reviewed Production pre-0006 schema, requiring the Supabase `authenticated` role and `auth.uid()` implementation. The disposable fixture supplies only stubs. The baseline does not provision Supabase grants or security infrastructure.
- Canonical SQL was transformed only to make `CREATE SCHEMA public` tolerant of an existing fresh-database schema and remove wrapper transactions from 0006, because Drizzle owns the migration transaction. Both new migration hashes are pinned in `baseline-manifest.json`.

## Disposable integration

```sh
python3 -m unittest discover -s backend/tests/migration_recovery -v
bash backend/tests/migration_recovery/docker/test_disposable_canonical.sh
```

This test provisions a clean disposable database, then Production-like and Test-like databases. It inserts synthetic users, provider accounts, plans, course grades, study-group visibility, and occurrence overrides, captures their row-level fingerprints, runs the actual `drizzle-orm@0.45.4` migrator twice, and asserts fingerprints are unchanged. The production-style fixture preserves the old historical 0000 journal entry. Test-style fixture creates new canonical adoption markers only after verifying the schema state.

**Adoption markers are simulated journal modifications in Docker.** The harness cannot be pointed at shared Test/Production. It is not a production adoption command.

## Remaining requirements before rollout

1. Test the actual repository `db:migrate` command or explicitly replace it with a guarded wrapper pointing to the canonical migration directory; forbid accidental `db:push`.
2. Define safe snapshot semantics and Drizzle Kit `generate`/`check` support for future schema changes. The canonical directory currently contains SQL and a valid journal but no schema snapshots. Do **not** run `drizzle-kit generate` with this directory yet.
3. Test exact Production/Test grants, RLS enforcement and Supabase infrastructure against authorized disposable copies; mere policy presence is not access-control testing.
4. Test data and journal adoption on disposable restored backups with realistic existing data.
5. Create reviewed operator-controlled journal adoption scripts only after full preflight and backup/rollback validation. Production migration 0006 remains gated by #218.
