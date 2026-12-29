# Backend Cloud Run secret-backed deployments

This procedure is a **separate deployment/security cleanup** from the one-time
Drizzle journal reconciliation in #197. It never runs database migrations.

## What the repository now does

- `.github/workflows/_deploy-backend.yml` deploys a `ci-preview` tagged revision
  **without moving normal backend traffic**. Its verifier inspects the exact
  tagged revision and calls its `/health` endpoint.
- GitHub Actions no longer passes backend database URLs, auth keys, passwords,
  or Resend keys as plaintext workflow `env_vars`.
- Test uses five named Secret Manager references, Production uses four. Production
  has no `GOOGLE_CLIENT_SECRET` in its existing workflow because Google OAuth is
  disabled there; if enabled later, provision and add a separate Production secret.
- Both environments mount the `sisukas-supabase-root-ca` certificate file and set
  `SISUKAS_DB_TLS_CA_FILE`. Strict TLS must pass in **each** environment before
  promotion. The retired `SISUKAS_DB_TLS_INSECURE` setting is rejected entirely.
- `CORS_ORIGINS` is passed as one quoted value. The backend preview verifier
  checks the exact comma-separated string. The workflow does not delete legacy
  malformed URL-named environment entries, since removing them should be a
  separately reviewed configuration-only revision.

## Prerequisites before merging or running this workflow

1. **Production-only setup (not yet verified):** create Secret Manager version `1`
   for each of the following with the *current, valid Production values*:
   `sisukas-prod-database-url`, `sisukas-prod-better-auth-secret`,
   `sisukas-prod-admin-password`. Existing `sisukas-prod-resend-api-key:1`
   is already in use; do not overwrite it. Avoid changing the database password
   or Better Auth signing key as part of this infrastructure refactor. If these
   values have been exposed, schedule rotation separately with service continuity
   and session invalidation in mind.
2. Confirm Test versions exist: `sisukas-test-database-url:1`,
   `sisukas-test-better-auth-secret:1`, `sisukas-test-resend-api-key:1`,
   `sisukas-test-google-client-secret:1`, `sisukas-test-admin-password:1`.
3. The root CA secret `sisukas-supabase-root-ca:1` must be accessible to **both**
   backend runtime service accounts (on the specific secret IAM policy). Verify
   the CA and strict TLS against **the actual Production pooler endpoint** before
   Production preview/promotion; local Test TLS success alone is insufficient.
4. Review the current traffic allocations and deployed configuration, keeping
   all credential values private. The GitHub Actions deployer must have rights
   to deploy Cloud Run services and use their runtime service accounts.
5. The backend source code with strict TLS policy must be present in the branch.
   Do **not** merge until Test's zero-traffic preview passes.

For each new Production secret, an operator can use a no-echo prompt to avoid
putting the value in shell history. Example (substitute name as needed):

```bash
python3 -c 'import getpass,sys;sys.stdout.write(getpass.getpass("Current Production DATABASE_URL: "))' |
  gcloud secrets create sisukas-prod-database-url \
    --project=sisukas-fastapi --replication-policy=automatic --data-file=-
```

If a secret exists, use `gcloud secrets versions add` instead. Use full
connection URL including its appropriate SSL mode, but never paste it into
chat, logs, git, or shell history. Grant the Production backend runtime service
account `roles/secretmanager.secretAccessor` **on each new secret**, not at the
whole-project level:

```bash
PROD_SA="$(gcloud run services describe sisukas-backend \
  --project=sisukas-fastapi --region=europe-north1 \
  --format='value(spec.template.spec.serviceAccountName)')"

for secret in sisukas-prod-database-url sisukas-prod-better-auth-secret sisukas-prod-admin-password sisukas-supabase-root-ca; do
  gcloud secrets add-iam-policy-binding "$secret" \
    --project=sisukas-fastapi \
    --member="serviceAccount:$PROD_SA" \
    --role=roles/secretmanager.secretAccessor
done
```

The runtime service account and GitHub Actions deployer have different roles.
Do not grant all secrets to the deployer unnecessarily.

## Preview verification and promotion

1. Trigger the relevant deployment workflow in a controlled environment. Note:
   the parent workflow also deploys other services and the frontend on branch
   pushes; review the overall release choreography before merging.
2. Backend deploy creates a `ci-preview` revision with **0% normal traffic**.
   The checker requires expected Secret Manager refs, CA mount, proper runtime
   and CORS values, then an HTTP 200 /health with a healthy database.
3. Separately test an authenticated application endpoint and, when appropriate,
   the relevant OAuth / email behavior. `/health` does not test those services.
4. Inspect the preview revision logs and **explicitly promote the actual revision
   name** after approval. Do not run `--to-latest` blindly. Example only:

```bash
# Replace SERVICE and REVISION with the revision you just validated.
gcloud run services update-traffic SERVICE \
  --project=sisukas-fastapi --region=europe-north1 \
  --to-revisions=REVISION=100
```

For a failed preview, leave the current revision serving traffic and investigate.
When credentials have been rotated, an old revision may no longer be a viable
rollback target.

## Legacy malformed CORS entries

Previous deployments introduced environment-variable **names** that look like
URLs. Although `CORS_ORIGINS` itself can be correct, those extra keys remain
when environment variables are merged. The checker warns without printing
secret values. Remove them later in a separately reviewed **zero-traffic**
configuration-only revision, and make sure no other environment variables or
Secret Manager references are lost. Do not run `--clear-env-vars` or an
unreviewed `--set-env-vars`, because these can remove live credentials.

## Production secrets not covered

The existing Production backend workflow does not deploy a Google OAuth client
secret because OAuth is currently disabled there. If that changes, use a
Production-specific Secret Manager resource. The Sisu wrapper and other
Cloud Run services have their own deployment files and credentials; this change
only migrates the **backend**. Review those separately.
