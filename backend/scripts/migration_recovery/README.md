# Database migrations and #197 recovery

**Start with [the backend database guide](../../DATABASE.md).** Most contributors should not run anything in this folder directly.

## Permanent interfaces

| Purpose | Command (from `backend/`) |
| --- | --- |
| Validate migration code and ensure schema generation is a no-op | `npm run db:check` |
| Generate a reviewed schema change | `npm run db:generate` |
| Apply canonical migrations to persistent Compose PostgreSQL 17 | `npm run db:migrate:local` |
| Apply canonical migrations to explicitly disposable PostgreSQL only | `npm run db:migrate` (requires special disposable env; see database guide) |
| Run disposable integration smoke checks | `npm run db:test:docker` |

The schema (`src/db/schema.ts`) and canonical migrations (`drizzle/migrations/`) are the normal contributor-facing files. `db:push` and `db:studio` are disabled. Normal scripts **cannot** migrate shared Test or Production databases. The persistent local Compose workflow is documented in [LOCAL-DATABASE.md](../../LOCAL-DATABASE.md).

## One-time #197 recovery (not normal development)

- [Recovery operations overview](docs/operations/TEST-FIRST-ADOPTION-RUNBOOK.md)
- [Test-only commit candidate](docs/operations/TEST-COMMIT-ADOPTION.md) — **not authorized for shared Test**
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
