# Database operations

The maintained procedure for authoring, reviewing, and deploying database migrations is in the [Sisukas documentation suite](https://docs.sisukas.eu/dev-guide/database-operations/). Start with [backend/README.md](README.md) for a local quickstart.

**Safety:** canonical SQL is in `drizzle/migrations/`. Applied migrations are immutable; `0000` and `0001` are pinned. New migration files are append-only and receive a `SET search_path TO public;` preamble automatically. Test requires manual approval and verified backups; Production migrations are disabled until its legacy journal and #218 are reconciled.

From `backend/`:

```sh
npm run db:generate
npm run db:generate:custom -- name
npm run db:migrate:local
npm run db:check
npm run db:test:docker
```

Do not invoke `drizzle-kit migrate` directly against Supabase or use `db:push`.
