# #197 — Supabase security verification (read-only + disposable)

This increment **does not reconcile migration journals**, configure Production
privileges or authorize the provider-identity migration in Production.

## Disposable PostgreSQL behavior

From the repository root:

```sh
python3 -m unittest discover -s backend/tests/migration_recovery -v
bash backend/tests/migration_recovery/docker/test_disposable_supabase_security.sh
```

The Docker harness runs `postgres:17` with no published port, installs the
minimal `authenticated` and `auth.uid()` fixtures, applies the canonical SQL,
and tests policy behavior as two UUID-shaped users. It validates that the
privileged role can see both, while `authenticated` only sees its own records,
can't insert another user's plan and cannot read `verification`. All fixture
rows and GRANTs are rolled back. This is **not** a Supabase JWT verification
or proof that the real `service_role` privileges match the fixture.

## Live Test and Production inventory — no writes

First select the appropriate environment's URL *locally*; do not paste it in
issues or logs. Run the same **read-only** SQL separately on both DBs:

```sh
psql "$TEST_DB_URL" -X -v ON_ERROR_STOP=1 -A -F $'\t' \
  -f backend/scripts/migration_recovery/audit_supabase_security.sql \
  > "$HOME/sisukas-197-investigation/test/security-inventory.tsv"

psql "$PRODUCTION_DB_URL" -X -v ON_ERROR_STOP=1 -A -F $'\t' \
  -f backend/scripts/migration_recovery/audit_supabase_security.sql \
  > "$HOME/sisukas-197-investigation/production/security-inventory.tsv"

diff -u \
  "$HOME/sisukas-197-investigation/production/security-inventory.tsv" \
  "$HOME/sisukas-197-investigation/test/security-inventory.tsv"
```

Use a database login authorized to inspect the necessary metadata, ideally a
read-only role. The inventory deliberately reports actual privileges rather
than inventing what Supabase grants *should* be. It selects no application
rows, provider tokens, or credential values. Treat role names, owner names and
policy definitions as internal configuration; keep the exports private.

Differences require investigation, not automatic fixes. Pay particular
attention to `authenticated` / `anon` access to `account`, `session` and
`verification`, plus privileged backend roles. Supabase-managed objects in
schemas other than `public` are outside the scope of this inventory.

## Remaining gates

- Verify security behavior in **actual Supabase** using appropriately scoped
  test accounts and role contexts, without changing production data.
- Obtain complete schema/ACL/role inventory and compare Test vs Production.
- Restore a representative backup into a disposable isolated environment.
- Design an explicit, reviewed journal adoption and rollback procedure.
- Keep `db:migrate` blocked for shared database URLs until those checks pass.
