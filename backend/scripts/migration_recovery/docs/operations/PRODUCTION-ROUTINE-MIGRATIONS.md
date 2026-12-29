# #238 — Guarded routine Production migrations (PR C)

The historical Production journal marker and canonical `0000` were adopted in a separately authorized operation. This routine workflow requires **exactly one** pending, independently reviewed migration and preserves the historical prefix. No workflow or deployment invokes it automatically.

## Preflight and planning (read-only)

Use the verified Supabase **Production** project URL (including pooler project ref in username if applicable) on **session-pooler port 5432**, and an independently checked TLS CA certificate (`.crt` is accepted). Copy `backend/production.env.example` to **Git-ignored** `backend/production.env`; the operator automatically loads that file. Set these values there:

- `PROD_DATABASE_URL` — PostgreSQL connection to Production (never Test).
- `SISUKAS_EXPECTED_PROD_HOST` — exact URL hostname from Supabase Production dashboard.
- `SISUKAS_EXPECTED_PROD_PROJECT_REF` — independently confirmed Production project reference.
- `SISUKAS_EXPECTED_PROD_SERVER` — `host(inet_server_addr())` from a read-only Production inspection.
- `SISUKAS_DB_TLS_CA_FILE` — trusted PostgreSQL CA certificate file.

Keep approval tokens and backup fingerprints out of this file; provide them only during separately approved application. Do not reuse `backend/.env` or Test settings.

Run `npm run db:preflight:prod`. It validates exact journal hashes, including the preserved historical marker, and prints pending migrations without applying them. `npm run db:verify:prod` refuses while anything is pending.

## Isolated real-migrator rehearsal (no live credentials)

From `backend/`, with Docker, OpenSSL, and local `node_modules` installed, run:

```bash
npm run db:test:prod-migrator:docker
```

This explicitly opt-in test starts PostgreSQL 17 inside a disposable Docker **internal** network, generates an ephemeral CA and TLS server certificate, copies only migration scripts and canonical SQL into an isolated fixture, and uses a deliberately fake project reference and `production.env`. It never reads the operator's real `backend/production.env` or connects to Supabase. It checks read-only planning, authorization refusals, actual `0001` SQL execution through the real `remote-prod.cjs` and Drizzle migrator, read-only verification, independent SQL postflight, and repeated-apply refusal. The backup fingerprint in this disposable-only fixture is synthetic and does **not** validate backup recoverability.

Docker is required and the rehearsal is never invoked by deployments or routine `db:check`. The existing `db:check` suite only verifies the harness contract offline.

## Post-merge Test deployment acceptance

After PR C is merged into `dev`, deploy through the established Test Cloud Run preview/promotion workflow. Confirm application authentication (email sign-in, Google OAuth if enabled, refresh/sign-out), redirect and callback URLs, session persistence, and database connectivity. Specifically verify that removing `BETTER_AUTH_URL` does not change the explicitly configured Better Auth `baseURL`. This is a **post-merge Test acceptance step**, not a pre-merge requirement. No Production deployment or live `0001` application is authorized by PR C.

## Explicit application — separate #218 approval needed

**Do not run the apply command as part of #238.** For `0001_provider_identity`, separately review #218 acceptance tests, existing-account compatibility, the current SQL SHA-256, and a backup/restore plan. Confirm the change window and project identity independently.

Before an approved one-migration apply, also set:

- `SISUKAS_PROD_REVIEWED_SQL_SHA256` — exact reviewed SHA-256 of the pending SQL file.
- `SISUKAS_PROD_BACKUP_SHA256` — SHA-256 of a verified private Production archive (fingerprint alone does not prove recoverability).
- `SISUKAS_PROD_MIGRATION_APPROVAL=APPLY_PRODUCTION_<reviewed-tag>` — explicit per-migration operator approval.

The operator then runs `npm run db:migrate:prod -- <reviewed-tag>`. This executes real SQL and may commit data/schema changes. No approval is implied by merging the PR. There must be **exactly one pending migration**; otherwise the command refuses.

After execution, independently inspect the journal, schema/index definitions, RLS and application functionality. Run `npm run db:verify:prod` after all expected migrations are present. On an ambiguous error or connection loss, **never blindly retry**: inspect current journal and objects first. Supabase Free lacks managed PITR; maintain and rehearse an appropriate private backup and recovery path.

### Scope

This PR enables a guarded operator command and its read-only plan, but makes **no live changes**. The first actual Production schema migration and Google identity acceptance remain under #218. The `0001` SQL does not perform account linking or data migrations; OAuth rollout still needs separate verification.
