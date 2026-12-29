# #238 — Guarded routine Production migrations (PR C)

The historical Production journal marker and canonical `0000` were adopted in a separately authorized operation. This routine workflow requires **exactly one** pending, independently reviewed migration and preserves the historical prefix. No workflow or deployment invokes it automatically.

## Preflight and planning (read-only)

Use the verified Supabase **Production** project URL (including pooler project ref in username if applicable), and an independently checked TLS CA bundle. Configure these variables privately:

- `PROD_DATABASE_URL` — PostgreSQL connection to Production (never Test).
- `SISUKAS_EXPECTED_PROD_HOST` — exact URL hostname from Supabase Production dashboard.
- `SISUKAS_EXPECTED_PROD_PROJECT_REF` — independently confirmed Production project reference.
- `SISUKAS_EXPECTED_PROD_SERVER` — `host(inet_server_addr())` from a read-only Production inspection.
- `SISUKAS_DB_TLS_CA_FILE` — trusted PostgreSQL CA certificate file.

Run `npm run db:preflight:prod` (or `npm run db:migrate:prod:dry-run`). It validates exact journal hashes, including the preserved historical marker, and prints pending migrations without applying them. `npm run db:verify:prod` refuses while anything is pending.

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
