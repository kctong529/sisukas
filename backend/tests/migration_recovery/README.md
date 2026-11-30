# Migration tests

Migration tests live in `backend/tests/` like other backend tests, but use Python
for static/recovery assertions and Bash + Docker for isolated PostgreSQL 17
integration scenarios. They intentionally do not use the Vitest runner.

From `backend/`:

```sh
npm run db:check        # Python regression tests + Drizzle no-op generation
npm run db:test:docker  # disposable PostgreSQL integration scenarios
```

- `test_*.py` — fast, no-network migration-guard and historical-recovery checks.
- `docker/test_disposable_smoke.sh` — supported Docker test entry point.
- `docker/test_disposable_*.sh` — individual disposable integration cases,
  including append-only schema changes, custom SQL, historical adoption and RLS.

SQL and historical fixtures remain under `scripts/migration_recovery/` because
those files are also used by the one-time recovery procedures. They are **not**
standalone new migrations. The versioned migration chain lives under
`drizzle/migrations/`.

The authoritative authoring and deployment instructions are in the
[Sisukas database migration guide](https://docs.sisukas.eu/dev-guide/database-migrations/).
