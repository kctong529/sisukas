# #197 — Backend workflow integration (Increment 6B)

**Do not target Test or Production yet.** The canonical SQL and snapshots are
not equivalent to a reviewed live journal-adoption procedure.

1. Run `bash backend/tests/migration_recovery/docker/test_disposable_drizzle_kit_generate.sh --export-snapshots` once, from the repository root. This repeats the no-op, additive and no-op Drizzle Kit checks before exporting the reviewed pair to `backend/drizzle/migrations/meta/`.
2. Review and commit `0000_snapshot.json` and `0001_snapshot.json`, together with the new `drizzle.config.cjs`, `package.json`, and guard.
3. Run `cd backend && npm run db:generate`. An unchanged `schema.ts` must report no changes. **Review every new SQL file** before committing. Custom PostgreSQL triggers, grants and RLS policies are outside Drizzle's snapshot model.
4. `npm run db:push` is deliberately refused. `npm run db:migrate` is refused by default. For a disposable PostgreSQL instance only, set `SISUKAS_DISPOSABLE_DB=1` and a port-qualified loopback `DATABASE_URL`, and run `npm run db:migrate`. This guard does not protect against local TCP forwarding to a remote DB: the operator must confirm the target is disposable.

The `db:migrate` command is **not the live adoption operation**. For a pre-existing schema, attempting it without validated journal adoption will replay the baseline and fail. Live adoption, Supabase grants/RLS checks, and rollback remain separate tasks.

Test before review:

```sh
python3 -m unittest discover -s backend/tests/migration_recovery -v
bash backend/tests/migration_recovery/docker/test_disposable_drizzle_kit_generate.sh --export-snapshots
cd backend && npm run db:generate
cd .. && bash backend/tests/migration_recovery/docker/test_disposable_backend_commands.sh
```
