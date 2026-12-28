# #238 — Production migration reconciliation plan

**Status:** PR A — read-only evidence collected; no Production journal changes authorized  
**Evidence date:** 2026-12-29  
**Related:** #197 (canonical migration recovery), #218 (Google authentication and provider identity)  
**Target:** Supabase Production, independently identified by its project reference and connection endpoint

## Objective and scope

Reconcile the existing Production Drizzle journal with the pinned canonical migration history **without replaying the baseline schema, changing application rows, or prematurely applying the provider-identity constraint**. This document records current read-only evidence and the conditions for a later, separately approved operation. It is **not** an execution authorization or a live-write runbook.

## Verified state

The following observations were collected against the operator-selected Production connection. The connection's Supabase project identity must still be independently matched to the Production dashboard; the database name `postgres`, role `postgres`, server IP and `expected_state` input alone do not prove which project was contacted.

| Check | Evidence / outcome |
| --- | --- |
| Canonical history | `0000_sisukas_baseline` (`1795000000000`) and `0001_provider_identity` (`1795000001000`) in `drizzle/migrations/meta/_journal.json`. |
| `0000` SQL SHA-256 | `bd37dd5f08278ed6f0b09f5af2b762aac7a297b8b709179ff8820147e393b37b` — matches `baseline-manifest.json`. |
| `0001` SQL SHA-256 | `8ff204e53f17239004878589bb57134d9e220a6736ffd51741df8c4d1088cd16` — matches `baseline-manifest.json`. |
| Local checks | `npm run db:check`: 76 tests passed and Drizzle generation was a no-op. `npm run db:test:docker`: disposable migration and security smoke suite passed. |
| Production historical-state classifier | `preflight_live_target.sql` with `expected_state=production_pre0006`: **PASS**, read-only; PostgreSQL 17.6. |
| Production migration journal | Exactly one row: `id=1`, `created_at=1769645984749`, `hash=b0a89b369ac699fb6f7f49e3c9c0ceab7b4123d94d12940d09d5495464a547ad`. Neither canonical marker is present. |
| Security inventory comparison | Production and Test exports from `audit_supabase_security.sql` compare identically (`diff -u` produced no differences): 97 entries, including 41 policies and 11 of 12 application tables with RLS enabled. |

**Limits:** A matching security inventory does not establish identical application schema/data, runtime RLS behavior or independent Production target identity. `course_snapshots` has RLS disabled and broad grants in **both** environments; record this as an existing security-review question, not new Production drift or a #238 change.

Full connection details, security inventories and any database archives must remain private and must **not** be committed or attached publicly. Retain only non-sensitive command results, counts, hashes and approvals in the PR/issue.

## Intended journal transition

| Marker | Before | After proposed baseline-only adoption |
| --- | --- | --- |
| Historical Production `1769645984749` | Present | Present, unchanged (including hash/id/timestamp) |
| Canonical `0000` (`1795000000000`) | Absent | Present with pinned hash and timestamp |
| Canonical `0001` (`1795000001000`) | Absent | **Absent**; reserved for a separately approved #218 migration |

The canonical `0000` represents an **already-existing baseline**, not schema DDL to replay. Only the reviewed metadata transition may be considered for the one-time adoption. Do **not** run the normal canonical migrator on Production as an adoption shortcut: it could advance to `0001` before authorization. Do not modify canonical SQL, rewrite the legacy marker or rerun the single-use Test adoption script.

## Remaining gates (not yet completed)

1. **Target and evidence freeze.** Independently verify the Supabase Production project reference and endpoint. Re-run the read-only classifier and journal inspection immediately before any operation; stop on drift. Pin the Git commit and exact SQL/script checksums.
2. **Schema and journal review.** Capture a fresh, private Production schema-only export and compare it to the pinned historical baseline with the existing recovery utilities. Resolve every difference, not merely table/policy counts. Confirm that the expected unique provider-identity index is still absent.
3. **Recovery readiness.** Verify recent, independently usable Supabase backup/PITR coverage and an actionable restore procedure. A scoped `public`/`drizzle` `pg_dump` is useful for rehearsal but **is not** complete Supabase disaster recovery. Record the restore owner and recovery window.
4. **Fresh isolated rehearsal.** Export a private, fresh Production `public`/`drizzle` archive; verify the archive; restore into disposable PostgreSQL; run the existing `rehearse_restored_adoption.sh --state production_pre0006` path and any revised baseline-only operation. Check complete journal state, pinned hashes, application-data fingerprints, RLS, indexes and idempotent handling of an already-adopted state. Do not expose the archive or connect the rehearsal to Production.
5. **Separate review and authorization.** Review a dedicated, small, fail-closed Production-only adoption SQL/command, its preflight, transaction boundary, postflight and ambiguous-commit procedure. Record explicit operator approval of the exact target, revision and mutation. PR merge is not approval to execute.
6. **Controlled operation and independent postflight.** Freeze concurrent schema changes for the change window. Execute only the approved journal-only operation. Recheck original and canonical rows, schema/security invariants, data fingerprints and existing application/magic-link flows using independent read-only checks. If the connection fails near `COMMIT`, inspect actual journal state before any retry.

**Stop conditions:** Incorrect or unverifiable project identity; changed original journal marker; unexpected schema, policy, grant or index; checksum mismatch; unverified or unusable recovery; stale archive; failed rehearsal; concurrent DDL; or missing independent approval. Never alter live journal records merely to satisfy a classifier.

## Dependency on #218

After baseline-only adoption has passed independent verification, #218 must separately review and apply `0001_provider_identity` (including a duplicate-provider-identity check and the unique index), then verify the index, preserved user/account/plan relationships, Google login/linking, and regression coverage for existing magic-link authentication. **Baseline adoption alone does not authorize or enable the Google OAuth Production rollout.**

## References

- `backend/drizzle/migrations/meta/_journal.json`
- `backend/drizzle/migrations/baseline-manifest.json`
- `backend/scripts/migration_recovery/preflight_live_target.sql`
- `backend/scripts/migration_recovery/audit_supabase_security.sql`
- `backend/scripts/migration_recovery/rehearse_restored_adoption.sh`
- `backend/scripts/migration_recovery/docs/operations/RESTORED-ADOPTION.md`
- `backend/scripts/migration_recovery/docs/operations/TEST-FIRST-ADOPTION-RUNBOOK.md`
- `backend/scripts/migration_recovery/docs/operations/TEST-COMMIT-ADOPTION.md`

**PR A acceptance:** this reviewed plan is committed together with the connection-diagnostics change; the evidence and open gates are explicit. **No Production writes are part of PR A.**
