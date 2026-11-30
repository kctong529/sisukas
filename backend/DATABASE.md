# Sisukas database development

This page is the **single starting point** for contributors. You do not need to understand #197's migration-recovery investigation to add a column or table.

## Source of truth

- `src/db/schema.ts`: application tables, columns, ORM-declared constraints and indexes.
- `drizzle/migrations/`: versioned SQL migrations and Drizzle Kit journal/snapshots. Treat applied migrations as **immutable**.
- `drizzle/sql/`: earlier manually authored SQL migrations retained for historical traceability. **Do not replay these on an existing database or use them as a parallel new-migration history.**
- `scripts/migration_recovery/`: one-time #197 recovery and disposable verification fixtures; see [index](scripts/migration_recovery/README.md).

## Persistent local development

Start the local PostgreSQL 17 service from the repository root, then apply
canonical migrations from `backend/`:

```bash
docker compose --profile local up -d postgres-dev
cd backend
npm ci
npm run db:migrate:local
npm run dev
```

Run `npm run db:smoke:local` in another terminal to test a real API/database read.
See [LOCAL-DATABASE.md](LOCAL-DATABASE.md) for environment variables and safe
stop/restart procedures. Never use `db:push` for local development.

## Everyday workflow

From `backend/` after `npm ci`:

```bash
# Read-only/offline checks and a no-op Drizzle Kit generation check
npm run db:check

# After intentionally editing src/db/schema.ts
npm run db:generate
# Review the resulting SQL, Drizzle snapshot and journal diff; commit together.

# Run disposable integration checks when editing migration infrastructure
npm run db:test:docker
```

**Review generated SQL before committing.** Some database behavior (RLS policies, grants, deferred triggers, Supabase-specific objects) is not modeled by the Drizzle schema snapshot: write and review explicit SQL for those changes and add corresponding tests. Schema generation is not an environment deployment.

### Applying migrations

`npm run db:migrate:local` is the supported **persistent Compose database** migration command. `npm run db:migrate` is **disabled for shared environments**. It is supported only against an explicitly disposable PostgreSQL instance with `SISUKAS_DISPOSABLE_DB=1` and a port-qualified loopback `DATABASE_URL`; an SSH/port-forwarded loopback could still reach a remote database, so this is not a security guarantee. Prefer the Docker integration harness.

`npm run db:push` and `npm run db:studio` are disabled. **Do not bypass the guard by invoking Drizzle Kit directly against shared databases.**

## Test, Production and release status

The canonical history was recovered under #197 because historical generated migration files were missing and Test/Production journals differed. A guarded local migrator does **not** make either shared database ready for automated migration execution. On **2026-11-30**, Supabase **Test** adopted the two pinned canonical journal markers in an explicitly authorized, journal-only transaction. Both the automatic and independently rerun read-only postflight checks passed (two markers, 12 public application tables, 41 policies, 11 RLS-enabled tables). **Production has not adopted the recovered history:** its historical journal must be preserved and its provider-identity migration remains gated under #218. Neither shared environment permits automatic migrations; there is intentionally no migration step in deployment workflows.

Read [the operator runbook](scripts/migration_recovery/docs/operations/TEST-FIRST-ADOPTION-RUNBOOK.md) before proposing a one-time migration-history reconciliation; get a separately reviewed, verified target and fresh backup. Production's provider-identity index change remains separately controlled under #218.

## CI

The migration CI workflow runs **both** `npm run db:check` (offline metadata and generation checks) and `npm run db:test:docker` (isolated PostgreSQL 17 integration tests) for migration-related pull requests and pushes to `dev`/`main`. It does not connect to Supabase or run shared-database migrations.

## Remote PostgreSQL TLS

The runtime verifies remote PostgreSQL server certificates by default. Local
Compose uses `sslmode=disable` only on loopback. A remote `DATABASE_URL` with
`sslmode=require` still uses certificate verification; the runtime strips that
option before configuring `pg` to avoid connection-string override behavior.
For a private CA, set `SISUKAS_DB_TLS_CA_FILE` to a mounted PEM certificate path
(or configure a trusted certificate chain in the runtime). If the existing
Supabase pooler certificate chain is not trusted by the Cloud Run image, verify
and install the appropriate CA before deploying this change. A temporary
`SISUKAS_DB_TLS_INSECURE=1` opt-in reproduces the previous behavior with an
explicit warning; do not make it the permanent deployment configuration.
**Check both Test and Production connection TLS before rollout.**
