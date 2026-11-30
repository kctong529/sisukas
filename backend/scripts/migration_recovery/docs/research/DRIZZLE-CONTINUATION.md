# #197 — Increment 4B: disposable real-Drizzle continuation

**No shared-database writes.** This is a deliberately isolated **proof of concept**, not an authorized adoption procedure. Uses the pinned `reference/production_pre0006.sql` and the tracked standalone `0006` SQL. It never uses `.env` or `DATABASE_URL`.

## Run (repository root)

```sh
python3 -m unittest discover -s backend/tests/migration_recovery -v
bash backend/tests/migration_recovery/docker/test_disposable_drizzle_continuation.sh
```

Requires Docker, Python 3 and internet access to install the *pinned* Drizzle ORM and pg dependencies into a disposable Node container. No PostgreSQL ports are exposed. A temporary directory is deleted after the test. The actual ORM runtime migrator is invoked, not a SQL reimplementation. If Docker cannot download images or npm packages, the test stops without modifying local or shared databases.

## What the proof exercises

1. **Fresh:** Supabase-compatible dummy prerequisites, then the pinned pre-0006 baseline, actual `0006` DDL (without its standalone transaction wrappers), and a harmless probe table, all passed to Drizzle's migrator.
2. **Production-like:** Pre-0006 schema with the authentic historical `0000` journal row. The harness *adds an explicitly synthetic adoption marker* for the new baseline, then asks Drizzle to apply the actual 0006 constraint and the probe.
3. **Test-like:** Post-0006 schema with no journal. The harness creates *synthetic adoption markers* for the baseline and already-present `0006`, then lets Drizzle apply the probe.
4. **Rerun:** Each successful scenario invokes Drizzle twice and asserts identical expected journal row timestamps/hashes and probe/index presence, plus 41 RLS policies.
5. **Negative:** A deliberately conflicting future journal timestamp is inserted in the disposable Production-like state and the probe removed. Drizzle's 0.45.x migrator might skip pending migrations due to its high-water-mark algorithm; explicit assertions must reject this state.

## Security and integrity limits

- **Synthetic markers are *not historical execution evidence*.** They represent hypothetical schema adoption; no marker in this harness is authorized for Test or Production.
- The harness creates a new 0.x-format journal with timestamps strictly higher than both old migration timestamps. This deliberately demonstrates the timestamp-watermark behavior; it does not solve all future metadata integrity problems.
- It tests minimal `authenticated` and `auth.uid()` fixtures, **not** real Supabase grants/roles, extensions or RLS isolation. The pinned schema dump excludes grants and is not sufficient for complete Supabase provisioning.
- No real user data is restored or compared. Data-preservation and rollback on restored, sanitized existing-database copies remain required.
- The disposable Node installation is intentionally *not* installed into the Sisukas backend's `node_modules`. Before production adoption, verify exact version resolution against `backend/package-lock.json` and confirm `drizzle-kit migrate` uses the same semantics.
- A passing test does not authorize resetting either database's journal, applying Production 0006, or enabling the `db:migrate` command against shared databases.

## Next

After this disposable proof passes: design the canonical repository-owned migration chain, verify **schema + grants** and data preservation against disposable restored copies, review a guarded adoption transaction with independent backups, test the actual `drizzle-kit migrate` CLI, and obtain an explicit rollout approval. Keep #218's Production 0006 release gate separate.
