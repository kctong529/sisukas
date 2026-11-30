# #197 — Disposable baseline provisioning test

This second increment tests **fresh provisioning only**, using the reviewed *Production pre-0006* public-schema candidate from the offline comparator. It does **not** create a Drizzle migration or reconcile any migration journal.

## Preconditions

- Docker daemon is running and `postgres:17` can be pulled.
- The original Test and Production dumps were collected with `pg_dump --schema-only --schema=public --no-owner --no-privileges`; the #197 comparison passed.
- A candidate was generated from the Production dump by `compare_baseline.py` and kept **outside the repository**. It must not include real user data.
- The candidate reflects a snapshot of the Production schema and is **not** itself a complete installation path for Supabase.

From the application repo root:

```sh
python3 -m unittest discover -s backend/tests/migration_recovery -v
bash backend/tests/migration_recovery/docker/test_disposable_baseline.sh \
  "$HOME/sisukas-197-investigation/comparison/production-baseline-CANDIDATE.sql"
```

The script starts a fresh `postgres:17` container with **no host port and no volumes**, installs temporary Supabase-compatible SQL test prerequisites (`authenticated` role and `auth.uid()`), applies the candidate, checks 12 tables, 41 RLS policies, 11 RLS-enabled tables, the active-plan index/trigger, and confirms that the provider identity index is initially absent. It then applies the **actual** `backend/drizzle/sql/0006_account_provider_identity_unique.sql` and verifies that two separate accounts cannot reuse one provider identity.

The container is automatically removed on success or failure. There are **no shared database connections** and no use of `DATABASE_URL`. The supplied password is only for a disposable database without any externally exposed port.

## Limitations and next steps

1. Local stub `auth.uid()` is only enough to parse and create RLS policies; it is **not** a Supabase security emulator. It does not test real JWTs, grants or policy enforcement. The role and function must **never** be copied into a shared database.
2. The public-schema dump deliberately omitted ACLs/grants and non-public schemas; this test therefore does **not** validate full Supabase provisioning or privilege equivalence.
3. Drizzle metadata adoption for the two historical states (Test missing journal; Production `0000` only) is **not** implemented. Do not initialize/modify shared journals.
4. The test only checks a selection of objects and index behavior, not an exhaustive semantic equality proof. Later compare canonical fresh `pg_dump` output against the baseline and run real RLS and integration tests with an appropriately isolated Supabase environment.
5. Keep standalone `0006` as a separately authorized Production change under #218; the harness applies it **only to its disposable container**.
6. The current backup under `backend/backups/` may contain user data: do not commit it. The generated candidate is private review evidence, not a versioned migration.
