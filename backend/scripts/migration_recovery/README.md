# Database migrations and #197 recovery

**Start with [backend/README.md](../../README.md) and the [documentation suite database guide](https://docs.sisukas.eu/dev-guide/database-migrations/).** Most contributors should not run anything in this folder directly.

## Permanent interfaces

| Purpose | Command (from `backend/`) |
| --- | --- |
| Validate migration code and ensure schema generation is a no-op | `npm run db:check` |
| Generate a reviewed schema change | `npm run db:generate` |
| Apply canonical migrations to persistent Compose PostgreSQL 17 | `npm run db:migrate:local` |
| Apply canonical migrations to explicitly disposable PostgreSQL only | `npm run db:migrate` (requires special disposable env; see database guide) |
| Run disposable integration smoke checks | `npm run db:test:docker` |

For custom SQL use `npm run db:generate:custom -- <name>`. Test preflight/preview/approval steps are in the documentation suite database operations guide.

The schema (`src/db/schema.ts`) and canonical migrations (`drizzle/migrations/`) are the normal contributor-facing files. `db:push` and `db:studio` are disabled. Both shared targets have separately approved operator workflows: `db:migrate:test` and guarded `db:migrate:prod`. Neither runs automatically; Production `0001` requires independent #218 authorization. The persistent local Compose workflow is documented in the [local development guide](https://docs.sisukas.eu/dev-guide/running-locally/).

## Current shared-database state (2026-12-29)

- **Test:** Canonical history successfully adopted by one approved journal-only transaction on 2026-11-30. Independent `verify_test_adoption.sql` postflight passed; application-level smoke testing passed; any later schema/grant comparison should be recorded separately. Never rerun `commit_test_adoption.sql`: it is a one-time transaction whose preconditions no longer hold.
- **Production:** A separately authorized **baseline-only** journal transaction on 2026-12-29 preserved the historical marker and adopted canonical `0000`; independent read-only postflight passed, with unchanged security inventory. The `0001_provider_identity` migration is **still pending** under #218. Only the guarded manual Production migrator may apply it, after separate approval; no deployment invokes migrations automatically.
- **Recovery limitation:** Test's scoped `public` archive was successfully restored and adoption-rehearsed. A broader Test `pg_dump` was made on 2026-11-30, verified readable with SHA-256, but **not fully restore-tested**. This limitation was explicitly accepted for the Test-only change and should not be represented as full Supabase disaster-recovery readiness. Backup artifacts remain private and outside Git.

## #197 investigation archive — start here

**Read the [chronological investigation index](docs/README.md)** for the order of evidence gathering, disposable experiments, operator approval, and Test adoption. The archived documents preserve their original increment names and conclusions; their historical “Next” instructions are **not a current work queue**.

The sequence begins with historical database classification, proceeds through an offline canonical-chain design and disposable Drizzle tests, and ends with the **completed 2026-11-30 Test journal-only adoption and postflight**. Production baseline reconciliation is complete as of 2026-12-29; #218 still controls the provider-identity schema change and authentication rollout.

Most contributors should use the [database migrations guide](https://docs.sisukas.eu/dev-guide/database-migrations/) instead; do not execute archived adoption scripts as part of normal development.

## Folder layout

- Routine migration guards (`guard_db.cjs` and `migration_history.cjs`) are in `../db/`, alongside local, Test and Production operators, including the target-specific ignored env-file loader.
- `check.sh`: offline developer/CI entry point; Docker test runners are under `../../tests/migration_recovery/docker/`.
- `verify_test_adoption.sql`, `preflight_live_target.sql`, `commit_test_adoption.sql`: one-time operator tooling; never run through automatic deployment or npm migrate.
- `reference/`, `disposable_*.sql`, `prepare_*.py`, `verify_*.cjs`: historical SQL fixtures and recovery helpers, not public workflow interfaces. All `test_disposable_*.sh` runners now live in `../../tests/migration_recovery/docker/`.
- `docs/research/`: chronological investigation notes.
- `docs/operations/`: backup, recovery, authorization and validation procedures.

Never commit dumps, credentials, or private inventory exports. The #197 scoped dumps are not full Supabase backups.
