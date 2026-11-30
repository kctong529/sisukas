# #197 — Scoped backup/restore rehearsal (Increment 8A)

**Purpose:** restore a *local* PostgreSQL 17 custom-format archive containing the `public` schema and, for Production, the `drizzle` migration journal into a disposable PostgreSQL 17 container. Verify the historically observed structure and journal **without changing Test or Production**.

## Capture backups (run locally; credentials must not be committed)

Use a trusted privileged read-only-capable connection (a normal RLS-restricted user will not back up all application records). `pg_dump` performs reads and takes locks compatible with ordinary activity, but a database backup can still impose load; coordinate with operators and verify endpoint identity before running. Store files in an access-controlled directory and do not upload dumps to issues or this chat.

```bash
umask 077
mkdir -p "$HOME/sisukas-197-investigation/backups"
# These are scoped rehearsal archives, NOT full disaster-recovery backups.
pg_dump "$TEST_DATABASE_URL" --format=custom --schema=public \
  --no-owner --no-acl --file="$HOME/sisukas-197-investigation/backups/test-public.dump"
pg_dump "$PRODUCTION_DATABASE_URL" --format=custom --schema=public --schema=drizzle \
  --no-owner --no-acl --file="$HOME/sisukas-197-investigation/backups/production-public-drizzle.dump"
```

If `--schema=drizzle` is missing on a different deployment, stop rather than silently changing the expected backup scope. Keep a **separate full disaster-recovery backup**, including all Supabase-managed schemas and an appropriate restoration plan. This scoped archive excludes `auth`, `storage`, extensions, global roles, original owners and grants.

## Verify in an isolated Docker container

Run from the repository root:

```bash
bash backend/scripts/migration_recovery/rehearse_local_restore.sh \
  --dump "$HOME/sisukas-197-investigation/backups/test-public.dump" \
  --state test_post0006
bash backend/scripts/migration_recovery/rehearse_local_restore.sh \
  --dump "$HOME/sisukas-197-investigation/backups/production-public-drizzle.dump" \
  --state production_pre0006
```

The script clears inherited connection variables, creates an ephemeral container without published ports, copies the archive only into that container, validates its TOC, installs minimal `auth.uid()`/`authenticated` prerequisites, restores with `pg_restore --exit-on-error --no-owner --no-acl`, and runs the existing read-only historical-state classifier. It reports row counts only. **It does not create adoption markers, call Drizzle, or update any remote system.** The fixture is NOT a complete Supabase environment. Never pass an untrusted archive to `pg_restore`.

A successful restore and classification **does not prove** recoverability of the full Supabase installation or preserve original ACLs/owners. It also does not verify application data equivalence to the live database (which might change during backup). A real adoption rehearsal will follow, including full inventory/data checks and an explicit rollback plan.

## Stop conditions

Stop on failed dump integrity, out-of-scope archive schema, missing `public` schema, missing expected journal, unexpected migration history, schema/RLS drift, restore errors or unexpectedly empty application data. Review database credentials and ensure the dump contains no sensitive information in logs; keep and delete archives according to project policy. Never use `drizzle-kit push` or journal writes as a repair action.

## Disposable synthetic integration test (no real backups needed)

```bash
bash backend/tests/migration_recovery/docker/test_disposable_restore_rehearsal.sh
```

This creates scoped `.dump` archives for both simulated historical states inside PostgreSQL containers, inserts synthetic rows, and restores each archive into **another** isolated container using the same restore utility. Run this before handling any real backup archive. Docker is required and the test does not execute in CI by default.
