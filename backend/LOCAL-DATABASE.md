# Local PostgreSQL development

This workflow provisions a **persistent, isolated PostgreSQL 17** database. It does not
use Supabase or the temporary databases created by migration tests.

From the repository root:

```sh
docker compose --profile local up -d postgres-dev
cd backend
npm ci
npm run db:migrate:local
```

The local database listens only on `127.0.0.1:55432`, database `sisukas_local`,
user `sisukas_local_user`, password `local_dev_only`. These development-only
credentials are intentionally different from the legacy PostgreSQL 16 service.

Copy `backend/.env.example` to `backend/.env` if needed (`make setup` copies it only when absent). To run the backend against the same database, use the following values in
`backend/.env` (do **not** commit the file):

```dotenv
DATABASE_URL=postgresql://sisukas_local_user:local_dev_only@127.0.0.1:55432/sisukas_local?sslmode=disable
DB_HOST=127.0.0.1
DB_PORT=55432
DB_NAME=sisukas_local
DB_USER=sisukas_local_user
DB_PASSWORD=local_dev_only
```

`DATABASE_URL` takes precedence in the backend. `sslmode=disable` is appropriate only for this local Docker container; do not use it for Supabase. If `backend/.env` already exists, update it manually because setup does not overwrite existing files. The local migration command
**does not use** `.env` or an inherited `DATABASE_URL`; it checks the actual
Compose container's PostgreSQL system identifier before running Drizzle.

## Everyday workflow

1. Update `backend/src/db/schema.ts`.
2. Run `npm run db:generate` and review the generated migration SQL.
3. Run `npm run db:migrate:local` to apply pending migrations to the persistent
   local database. Running it again should be harmless.
4. Run `npm run db:check` and the Docker integration suite before submitting a PR.

`docker compose --profile local stop postgres-dev` preserves your data.
**Do not run `docker compose down -v`** unless you intend to delete volumes;
that command can remove unrelated Compose volumes too. The legacy `postgres`
service and `postgres_data` volume are deliberately unchanged. No automatic
PostgreSQL 16→17 volume upgrade is attempted.

The local `auth.uid()` compatibility function is a **minimal test substitute**,
not full Supabase authentication. Local schema/RLS functionality is testable,
but this database does not reproduce every Supabase capability.

## Troubleshooting

- Port 55432 already used: free the port; the guard intentionally rejects a
  different mapping.
- Existing data with no canonical journal: the command refuses to adopt it.
  Use a separately reviewed migration or restore procedure; it never resets it.
- Changing the image major version or deleting volumes is not an implicit
  migration step.
- Supabase Test and Production must never be passed to this command.

## Check the running backend against local data

Start the backend with `npm run dev`, then in a second terminal run:

```sh
npm run db:smoke:local
```

This validates the Compose database identity and canonical journal, inserts a unique
short-lived row into `course_snapshots`, calls the real backend's `/health` and
`/api/course-snapshots/status` endpoints, then removes only its own row. It does
not invoke Sisu or Supabase. Run against your **local development backend only**.

In `NODE_ENV=development`, the backend refuses remote `DATABASE_URL` hosts by
default, even if `DB_HOST` says `127.0.0.1`. To deliberately use a remote
development database, set `SISUKAS_DB_TARGET=remote` and configure TLS; do not
set this for routine local development. Deployments with `ENVIRONMENT=test` or
`ENVIRONMENT=production` bypass the local-target guard, but remote PostgreSQL
connections now require verified TLS by default. See [DATABASE.md](DATABASE.md)
for remote certificate/CA configuration and rollout cautions. Loopback
checks cannot distinguish local PostgreSQL from an SSH tunnel, so the local
migration and smoke commands independently verify the Compose server identity.
