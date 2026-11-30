# Database migrations and #197 recovery

**Start with [backend/README.md](../../README.md) and the [documentation suite database guide](https://docs.sisukas.eu/dev-guide/database-operations/).** Most contributors should not run anything in this folder directly.

## Permanent interfaces

| Purpose | Command (from `backend/`) |
| --- | --- |
| Validate migration code and ensure schema generation is a no-op | `npm run db:check` |
| Generate a reviewed schema change | `npm run db:generate` |
| Apply canonical migrations to persistent Compose PostgreSQL 17 | `npm run db:migrate:local` |
| Apply canonical migrations to explicitly disposable PostgreSQL only | `npm run db:migrate` (requires special disposable env; see database guide) |
| Run disposable integration smoke checks | `npm run db:test:docker` |

For custom SQL use `npm run db:generate:custom -- <name>`. Test preflight/preview/approval steps are in the documentation suite database operations guide.

The schema (`src/db/schema.ts`) and canonical migrations (`drizzle/migrations/`) are the normal contributor-facing files. `db:push` and `db:studio` are disabled. Only the separately approved `db:migrate:test` operator workflow may migrate shared Test; Production remains blocked. The persistent local Compose workflow is documented in [LOCAL-DATABASE.md](../../LOCAL-DATABASE.md).

## Current shared-database state (2026-11-30)

- **Test:** Canonical history successfully adopted by one approved journal-only transaction on 2026-11-30. Independent `verify_test_adoption.sql` postflight passed; application-level post-adoption smoke and fresh schema/grant comparisons are still to be recorded. Never rerun `commit_test_adoption.sql`: it is a one-time transaction whose preconditions no longer hold.
- **Production:** Historical `0000` journal remains unchanged. The canonical baseline adoption is **not performed**; provider-identity migration `0001` remains pending under #218. Do not execute the normal Drizzle migrator against Production.
- **Recovery limitation:** Test's scoped `public` archive was successfully restored and adoption-rehearsed. A broader Test `pg_dump` was made on 2026-11-30, verified readable with SHA-256, but **not fully restore-tested**. This limitation was explicitly accepted for the Test-only change and should not be represented as full Supabase disaster-recovery readiness. Backup artifacts remain private and outside Git.

## One-time #197 recovery (not normal development)

- [Recovery operations overview](docs/operations/TEST-FIRST-ADOPTION-RUNBOOK.md)
- [Test-only commit candidate](docs/operations/TEST-COMMIT-ADOPTION.md) — **completed on Test; do not rerun**
- [Post-adoption verifier](docs/operations/TEST-POST-ADOPTION.md)
- [Restore rehearsal](docs/operations/RESTORE-REHEARSAL.md) and [restored adoption rehearsal](docs/operations/RESTORED-ADOPTION.md)
- [Supabase security verification](docs/operations/SUPABASE-SECURITY.md)

Historical experiments are documented under [`docs/research/`](docs/research/). They explain why the canonical chain was created but **are not steps new contributors must repeat**.

## Folder layout

- `guard_db.cjs`: strict adapter used by `db:generate` and disposable `db:migrate`.
- `check.sh`, `test_disposable_smoke.sh`: maintained developer/CI entry points.
- `verify_test_adoption.sql`, `preflight_live_target.sql`, `commit_test_adoption.sql`: one-time operator tooling; never run through automatic deployment or npm migrate.
- `reference/`, `disposable_*.sql`, `test_disposable_*.sh`, `prepare_*.py`, `verify_*.cjs`: historical fixtures and low-level integration test implementations, not public workflow interfaces.
- `docs/research/`: chronological investigation notes.
- `docs/operations/`: backup, recovery, authorization and validation procedures.

Never commit dumps, credentials, or private inventory exports. The #197 scoped dumps are not full Supabase backups.
