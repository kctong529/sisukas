# #197 migration recovery — chronological investigation index

This is a **historical record of how Sisukas recovered its Drizzle migration history**, not a procedure to rerun. Read top to bottom to understand the decisions and evidence. The headings and “Next” sections in individual reports describe the state **at that earlier investigation checkpoint**, not the current state.

**Current outcome (2026-11-30):** Supabase **Test** adopted the two canonical journal markers in a reviewed, one-time transaction. Independent SQL postflight and manual application smoke testing passed. **Production** was not changed: its historical journal still needs a separately approved transition, and #218's provider-identity migration remains pending. The broader Test backup was checksum-verified but not fully restore-tested; the accepted limitation is preserved in the adoption record.

## Investigation and design

| Order | Report | What it established |
| --- | --- | --- |
| 01 | [Disposable baseline](research/DISPOSABLE-BASELINE.md) | Tested provisioning the reviewed pre-0006 schema on isolated PostgreSQL 17; not yet a Drizzle migration. |
| 02 | [Historical states](research/HISTORICAL-STATES.md) | Classified the different Test (post-0006, no journal) and Production (pre-0006, historical journal) states. |
| 03 | [Adoption plan, Increment 4A](research/ADOPTION-PLAN.md) | Defined a pinned baseline and guarded offline adoption design. |
| 04 | [Drizzle continuation, Increment 4B](research/DRIZZLE-CONTINUATION.md) | Exercised Drizzle's actual timestamp-based migration continuation on disposable databases. |
| 05 | [Canonical chain](research/CANONICAL-CHAIN.md) | Pinned the two canonical migrations and checked their fresh/continuation behavior. |
| 06 | [Drizzle Kit generation, Increment 6A](research/DRIZZLE-KIT-GENERATION.md) | Reconstructed and verified migration snapshots and future generation behavior. |
| 07 | [Workflow integration, Increment 6B](research/WORKFLOW-INTEGRATION.md) | Introduced guarded local commands, preserving a hard boundary from shared environments. |

## Safety evidence and live Test adoption

| Order | Report | What it established |
| --- | --- | --- |
| 08 | [Supabase security verification](operations/SUPABASE-SECURITY.md) | Reviewed RLS, grants and security inventory, with behavior tests in disposable PostgreSQL. |
| 09 | [Scoped restore rehearsal, Increment 8A](operations/RESTORE-REHEARSAL.md) | Restored scoped archives in isolated databases; not a full Supabase disaster-recovery test. |
| 10 | [Restored adoption rehearsal, Increment 8B](operations/RESTORED-ADOPTION.md) | Verified marker adoption on copies of real Test/Production archives without shared writes. |
| 11 | [Test-first adoption runbook, Increment 9](operations/TEST-FIRST-ADOPTION-RUNBOOK.md) | Defined independent preflight, backup evidence, operator approvals and stop conditions. |
| 12 | [Rollback-only preview, Increment 10](operations/TEST-ROLLBACK-PREVIEW.md) | Demonstrated that a live Test journal-creation attempt could be rolled back without a persistent journal. |
| 13 | [Test commit adoption](operations/TEST-COMMIT-ADOPTION.md) | Recorded the approved journal-only **COMMIT** and pinned change evidence on 2026-11-30. **Do not rerun.** |
| 14 | [Test post-adoption acceptance](operations/TEST-POST-ADOPTION.md) | Recorded independent read-only journal/schema verification; application smoke was subsequently confirmed. |

## Reading boundaries

- **Historical reports are not runbooks for a new migration.** For adding a table, generating custom SQL, or applying future migrations, use the [maintained migration guide](https://docs.sisukas.eu/dev-guide/database-migrations/) and `backend/README.md`.
- **Do not replay one-time adoption scripts** on Test. The Test journal already contains the canonical markers.
- **Do not apply migrations to Production** from these historical instructions; its journal reconciliation and #218 are independent operations.
- Some historical reports say that a task is “pending” or that shared writes are prohibited. Those are accurate **as of that checkpoint**, not necessarily today. The current environment status is in the parent [recovery README](../README.md).
- Sensitive database exports, role inventories and connection details belong outside Git; scoped dumps are not full Supabase backups.
