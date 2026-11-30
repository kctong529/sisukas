# #197 — Increment 8B: adoption on isolated restored scoped backups

This rehearsal **only** reads a local custom-format archive and runs SQL against a newly created, ephemeral `postgres:17` Docker container. It does **not** connect to Supabase, publish a PostgreSQL port, or authorize changing shared migration journals. It accepts only the expected historic classifications:

- `test_post0006`: no preexisting Drizzle journal; the provider-identity index is present. The rehearsal records canonical baseline `0000` and provider identity `0001`, then invokes the actual `drizzle-orm@0.45.4` migrator twice to prove both are skipped.
- `production_pre0006`: historical `0000` journal entry exists and the provider-identity index is absent. The rehearsal preserves the original journal entry, appends **only** the canonical baseline marker, and verifies that `0001` remains unapplied. **It deliberately does not invoke the full migrator**, which would apply provider identity before #218 authorizes it.

Both scenarios verify the original historical-state classifier **before writing to the disposable copy**, enforce pinned canonical SQL hashes, and compare a fingerprint of all public application tables before and after the rehearsal. Production additionally verifies that the historical journal row is unchanged. The only persisted changes inside the container are canonical journal records; the container is removed at exit.

The local dumps are sensitive: they may include user emails, provider access/refresh tokens, sessions and application data. Keep archives private. Do not upload archives, mount them into publicly accessible services, or commit them. Scoped `public` / `drizzle` dumps are **not full Supabase disaster-recovery backups**; they omit managed schemas, extensions, ownership and ACL details.

## Run the synthetic test first

From the repository root:

```bash
python3 -m unittest discover -s backend/tests/migration_recovery -v
bash backend/tests/migration_recovery/docker/test_disposable_restored_adoption.sh
```

## Rehearse locally stored real backups

Use the successfully restored archives from Increment 8A:

```bash
bash backend/scripts/migration_recovery/rehearse_restored_adoption.sh \
  --dump "$HOME/sisukas-197-investigation/backups/test-public.dump" \
  --state test_post0006

bash backend/scripts/migration_recovery/rehearse_restored_adoption.sh \
  --dump "$HOME/sisukas-197-investigation/backups/production-public-drizzle.dump" \
  --state production_pre0006
```

Both scripts always remove their disposable containers. A missing file, unexpected history, mismatched SQL checksum, changed application-data fingerprint, or unexpected migration boundary is fatal. Neither takes a database URL. `POSTGRES_PASSWORD=disposable-only` is local container-only.

## What is *not* demonstrated

- Actual adoption of Supabase Test or Production migration journals (not performed).
- A live backup point-in-time consistency or complete Supabase disaster recovery exercise.
- Supabase-managed roles/grants, which are excluded from the scoped archive.
- Safety of running the full canonical `db:migrate` command on Production before #218.
- Migration rollbacks or the operator-approved live adoption runbook.

The next increment should design a manual, independently reviewed, reversible Test-first adoption runbook; do **not** automatically reuse the disposable adoption SQL on shared databases.
