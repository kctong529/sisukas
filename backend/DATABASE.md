# Sisukas database development

This page is the **single starting point** for contributors. You do not need to understand #197's migration-recovery investigation to add a column or table.

## Source of truth

- `src/db/schema.ts`: application tables, columns, ORM-declared constraints and indexes.
- `drizzle/migrations/`: versioned SQL migrations and Drizzle Kit journal/snapshots. Treat applied migrations as **immutable**.
- `drizzle/sql/`: earlier manually authored SQL migrations retained for historical traceability. **Do not replay these on an existing database or use them as a parallel new-migration history.**
- `scripts/migration_recovery/`: one-time #197 recovery and disposable verification fixtures; see [index](scripts/migration_recovery/README.md).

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

`npm run db:migrate` is **disabled for shared environments**. It is supported only against an explicitly disposable PostgreSQL instance with `SISUKAS_DISPOSABLE_DB=1` and a port-qualified loopback `DATABASE_URL`; an SSH/port-forwarded loopback could still reach a remote database, so this is not a security guarantee. Prefer the Docker integration harness.

`npm run db:push` and `npm run db:studio` are disabled. **Do not bypass the guard by invoking Drizzle Kit directly against shared databases.**

## Test, Production and release status

The canonical history was recovered under #197 because historical generated migration files were missing and Test/Production journals differed. A guarded local migrator does **not** make either shared database ready for automated migration execution. As of this branch snapshot, the shared journal-adoption work remains **unexecuted**. There is intentionally no automatic migration step in the deployment workflows.

Read [the operator runbook](scripts/migration_recovery/docs/operations/TEST-FIRST-ADOPTION-RUNBOOK.md) before proposing a one-time migration-history reconciliation; get a separately reviewed, verified target and fresh backup. Production's provider-identity index change remains separately controlled under #218.

## CI

The migration CI workflow runs `npm run db:check` on migration-related pull requests, using only local source files and no database URL. `npm run db:test:docker` runs disposable PostgreSQL integration tests on demand (and may be added to protected CI when runner resources permit).
