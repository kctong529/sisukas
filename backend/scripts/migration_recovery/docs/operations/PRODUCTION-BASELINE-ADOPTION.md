# #238 — Production baseline-only adoption (PR B)

**Status:** review and isolated rehearsal only. **Merging PR B does not authorize a live Production write.** The separately approved Production change window follows review of this PR, fresh live evidence, backup/recovery validation, and a successful rehearsal from a current scoped Production archive.

This increment adds `commit_production_baseline.sql`, a one-time transaction that only inserts canonical Drizzle marker `0000`, and `verify_production_baseline.sql`, a separate read-only postflight. It does **not** apply `0001_provider_identity`, modify any application row, or enable normal Production migration commands.

## Already established by PR A

- `production_pre0006` read-only classifier passed; original journal contains only `id=1`, timestamp `1769645984749` and pinned hash `b0a89b369ac699fb6f7f49e3c9c0ceab7b4123d94d12940d09d5495464a547ad`.
- Canonical migration `0000` is pinned to `bd37dd5f08278ed6f0b09f5af2b762aac7a297b8b709179ff8820147e393b37b` and timestamp `1795000000000`.
- `0001` (`1795000001000`) is pending under #218, not approved by this operation.
- Test and Production security inventories matched in the PR A evidence; this is not a full behavioral or data comparison.

## Offline review and rehearsal

From the repository root:

```bash
python3 -m unittest discover -s backend/tests/migration_recovery -p 'test_production_baseline.py' -v
bash -n backend/tests/migration_recovery/docker/test_disposable_production_baseline.sh
bash backend/tests/migration_recovery/docker/test_disposable_production_baseline.sh
```

The Docker test has **no database URL input and no published ports**. It creates a disposable PostgreSQL 17 database from the pinned historical fixture, seeds application rows, verifies wrong-approval and wrong-target refusals, applies the actual reviewed SQL, confirms independent postflight, checks a data fingerprint, and verifies a second execution is refused. This synthetic test is necessary but not sufficient.

Separately rehearse with a **fresh, private** Production `public`/`drizzle` archive, using the existing isolated restore procedure:

```bash
bash backend/scripts/migration_recovery/rehearse_restored_adoption.sh \
  --dump /absolute/private/path/production-public-drizzle.dump \
  --state production_pre0006
```

That script uses disposable-only `adopt_restored_state.sql`, not the new live-operation SQL. **Before live approval**, extend or manually perform a fresh restored-copy test of the *exact* `commit_production_baseline.sql` and `verify_production_baseline.sql` against the same archive, including the actual target-identity inputs for the disposable copy. The disposable SQL and this reviewed live SQL must yield the same journal state. Compare all `public` application-data fingerprints and security inventories before/after. Do not assume synthetic Docker success substitutes for restored-copy execution.

## Approval gates before a future live operation

1. Independently confirm the Supabase Production project reference and its connection endpoint in the dashboard. `current_database() = postgres`, server IP, port and role **alone are not a project identity**. Confirm hostname/project identity outside SQL. No pooler or dynamically rerouted endpoint without an explicit review of identity expectations.
2. Re-run `preflight_live_target.sql -v expected_state=production_pre0006` and direct journal verification. Any drift is a stop condition.
3. Reconfirm canonical SQL hashes, exact reviewed Git revision, and the checksum of the adoption SQL.
4. Compare fresh Production schema against the pinned historical reference, including policy/grant and index definitions. Counts alone cannot establish structural parity.
5. Establish a usable Production backup/PITR and independently rehearsed recovery route. The `public`/`drizzle` archive is only a rehearsal artifact, **not** full Supabase recovery.
6. Successfully execute the *exact* proposed transaction and verifier on a fresh isolated restored Production archive, and compare schema/security and public-row fingerprints.
7. Freeze concurrent schema changes; obtain distinct operator approval for the reviewed transaction, target, and change window. PR merge is not authorization.

## One-time operation contract (not execution authorization)

`commit_production_baseline.sql` requires all five psql variables:

- `production_adoption_approval=COMMIT_SISUKAS_238_PRODUCTION_BASELINE_ONLY`
- `expected_database`, `expected_role`, `expected_server_address`, `expected_server_port` (recorded from independent live inspection; server address must be the bare IP string)

The script checks these values, PostgreSQL major version, structural invariants, missing provider index, and the **exact** one-row historical journal under an exclusive journal table lock. Its only DML is insertion of the canonical `0000` marker. It fails closed on a repeat invocation. It uses short timeouts and an advisory transaction lock.

A successful `COMMIT` must be followed with `verify_production_baseline.sql` in a **new connection** and independently compared against before/after fingerprints and security inventory. In the event of a disconnect near `COMMIT`, **do not retry**: perform the independent read-only postflight and investigate actual state first.

## Limits and next dependency

- The SQL's structural checks are deliberately not a full schema diff: perform the separate reviewed schema comparison before authorization.
- `verify_production_baseline.sql` validates expected journal, provider-index absence, and policy/RLS counts, not complete data or privilege equality. Retain the independent before/after comparison as part of operational evidence.
- The SQL checks server address/port/role/database but cannot prove Supabase project identity. The operator must perform that check independently.
- Never run the normal Production migrator as a substitute. `0001_provider_identity` remains blocked until separate #218 approval and acceptance testing.
