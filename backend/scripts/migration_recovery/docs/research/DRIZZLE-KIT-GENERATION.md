# #197 — Drizzle Kit generation probe (Increment 6A)

The canonical migration directory has validated SQL and `meta/_journal.json`, but **no snapshots**. The production `db:generate` command must **not** target that directory before snapshots are validated.

Run from the repository root:

```sh
python3 -m unittest discover -s backend/tests/migration_recovery -v
bash backend/tests/migration_recovery/docker/test_disposable_drizzle_kit_generate.sh
```

This Docker-only, **database-free** harness installs exactly `drizzle-kit@0.31.8` and `drizzle-orm@0.45.4` into a temporary workspace. It generates an initial ORM snapshot from `src/db/schema.ts`, constructs staged snapshots for the canonical pre-0006 and post-0006 migrations, and checks:

1. The generated snapshot is Drizzle PostgreSQL v7 and includes 12 application tables.
2. The pre-0006 snapshot differs only by removal of the expected provider identity unique index.
3. Generating from an unchanged post-0006 schema with the staged canonical history creates no new migration.
4. Adding one disposable table to the copied schema creates exactly one additive SQL migration.
5. Generating again produces no further changes.

All generated files live in a temporary directory and are removed at exit. No database connection is used, and the script unsets common connection variables. It does **not** alter the backend Drizzle config, npm scripts, existing canonical migrations, or any shared database journal.

If this passes, separately review the produced snapshot semantics before adding them to `backend/drizzle/migrations/meta/` and switching to the canonical generation config. The eventual migration command must be explicitly guarded and tested against disposable PostgreSQL first. RLS policies, procedural triggers, grants and Supabase infrastructure remain SQL-owned and are not represented by `schema.ts` snapshots.
