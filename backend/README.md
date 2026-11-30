# Sisukas backend

TypeScript/Node.js backend for the Sisukas course-planning service, including the HTTP API, authentication and PostgreSQL persistence.

## Quick start

From the repository root:

```sh
docker compose --profile local up -d postgres-dev
cd backend
npm ci
npm run db:migrate:local
npm run dev
```

Run `npm run db:smoke:local` in another terminal once the local API starts. Never run schema push or unguarded Drizzle migrations on shared Test or Production databases.

## Documentation

The **Sisukas documentation suite** is the source of truth for contributor and maintenance instructions:

- [Local development](https://docs.sisukas.eu/dev-guide/running-locally/)
- [Database migrations](https://docs.sisukas.eu/dev-guide/database-migrations/)
- [Environment variables](https://docs.sisukas.eu/dev-guide/env/)

Disposable migration integration tests live in [`tests/migration_recovery/docker/`](tests/migration_recovery/docker/); the one-time #197 operational recovery tools remain in [`scripts/migration_recovery/`](scripts/migration_recovery/README.md). Local-only setup and migration authoring are maintained in the documentation suite.
