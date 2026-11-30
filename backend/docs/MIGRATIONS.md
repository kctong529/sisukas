# Database migration maintenance

The **authoritative guide** is the [Sisukas database operations documentation](https://docs.sisukas.eu/dev-guide/database-operations/) in the separate `sisukas-docs` repository. Maintain the full Test/Production operator procedures there, not in this backend folder.

From `backend/`: `npm run db:generate`, `npm run db:generate:custom -- name`, `npm run db:migrate:local`, `npm run db:check`, `npm run db:test:docker`.

**Important:** Newly generated migrations are automatically prefixed with `SET search_path TO public;` and a Drizzle statement breakpoint. Keep that preamble when reviewing or editing new migration SQL; the recovered baseline clears session `search_path`, and unqualified Drizzle-generated tables otherwise fail in fresh upgrades. Never edit the pinned `0000`/`0001` migrations.

**Shared databases:** Test requires a separately approved operator runbook. All routine Production migration commands remain disabled pending history reconciliation and #218. Do not execute shared migrations just to validate the tool.
