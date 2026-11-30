#!/usr/bin/env bash
# #197: execute actual npm scripts against disposable PostgreSQL 17 only.
set -Eeuo pipefail
[[ $# -eq 0 ]] || { echo 'No arguments accepted' >&2; exit 2; }
command -v docker >/dev/null || { echo 'Docker required' >&2; exit 2; }
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
backend="$root/backend"
[[ -f "$backend/drizzle/migrations/meta/0000_snapshot.json" && -f "$backend/drizzle/migrations/meta/0001_snapshot.json" ]] || {
  echo 'Run snapshot export first: test_disposable_drizzle_kit_generate.sh --export-snapshots' >&2; exit 2;
}
work="$(mktemp -d)"
container="sisukas197-commands-$$"
cleanup() { docker rm -f "$container" >/dev/null 2>&1 || true; rm -rf "$work"; }
trap cleanup EXIT
unset DATABASE_URL DIRECT_URL SUPABASE_DB_URL PGHOST PGPORT PGUSER PGPASSWORD PGDATABASE
mkdir -p "$work/backend/src/db" "$work/backend/scripts/migration_recovery"
cp "$backend/src/db/schema.ts" "$work/backend/src/db/schema.ts"
cp "$backend/drizzle.config.cjs" "$work/backend/drizzle.config.cjs"
cp "$backend/scripts/migration_recovery/guard_db.cjs" "$work/backend/scripts/migration_recovery/guard_db.cjs"
cp "$backend/scripts/migration_recovery/migration_history.cjs" "$work/backend/scripts/migration_recovery/migration_history.cjs"
cp -R "$backend/drizzle" "$work/backend/drizzle"
cat > "$work/backend/package.json" <<'JSON'
{"name":"sisukas-197-command-probe","private":true,"version":"0.0.0","scripts":{"db:generate":"node scripts/migration_recovery/guard_db.cjs generate","db:migrate":"node scripts/migration_recovery/guard_db.cjs migrate","db:push":"node scripts/migration_recovery/guard_db.cjs push"},"dependencies":{"drizzle-orm":"0.45.4","drizzle-kit":"0.31.8","pg":"8.16.3"}}
JSON
docker run -d --name "$container" -e POSTGRES_PASSWORD=disposable-only postgres:17 >/dev/null
for attempt in $(seq 1 40); do
  if docker exec "$container" pg_isready -U postgres -d postgres >/dev/null 2>&1; then break; fi
  sleep 1
done
docker exec "$container" pg_isready -U postgres -d postgres >/dev/null
# Explicitly remove the default public schema before replaying the baseline.
docker exec -i "$container" psql -X -v ON_ERROR_STOP=1 -U postgres -d postgres -f - < "$backend/scripts/migration_recovery/disposable_prerequisites.sql" >/dev/null
node_run() {
  docker run --rm --network "container:$container" -v "$work/backend:/work" -w /work     -e npm_config_cache=/work/.npm node:22-bookworm sh -c "$1"
}
node_run 'npm install --ignore-scripts --no-audit --no-fund --save-exact >/dev/null && npm ls drizzle-kit drizzle-orm pg --depth=0'
echo '== Verify db:push is disabled =='
if node_run 'npm run db:push' >/dev/null 2>&1; then echo 'FAIL: db:push unexpectedly succeeded' >&2; exit 1; fi
echo '== Verify remote migrations are refused =='
if node_run 'SISUKAS_DISPOSABLE_DB=1 DATABASE_URL=postgresql://u:p@somehost.example:5432/test npm run db:migrate' >/dev/null 2>&1; then
  echo 'FAIL: remote migration command accepted' >&2; exit 1;
fi
echo '== Verify normal db:migrate is refused =='
if node_run 'npm run db:migrate' >/dev/null 2>&1; then echo 'FAIL: unguarded migrate accepted' >&2; exit 1; fi
echo '== Run the actual db:generate command (expect no new SQL) =='
node_run 'npm run db:generate'
[[ "$(find "$work/backend/drizzle/migrations" -maxdepth 1 -name '*.sql' | wc -l | tr -d ' ')" == 2 ]] || {
  echo 'FAIL: unexpected generated schema migration' >&2; exit 1;
}
echo '== Run actual guarded npm db:migrate twice on disposable PG17 =='
for pass in 1 2; do
  node_run 'SISUKAS_DISPOSABLE_DB=1 DATABASE_URL=postgresql://postgres:disposable-only@127.0.0.1:5432/postgres npm run db:migrate'
  docker exec -i "$container" psql -X -v ON_ERROR_STOP=1 -U postgres -d postgres <<'SQL' >/dev/null
DO $$ BEGIN
 IF (SELECT count(*) FROM drizzle.__drizzle_migrations) <> 2 THEN RAISE EXCEPTION 'journal count mismatch'; END IF;
 IF (SELECT count(*) FROM pg_policies WHERE schemaname='public') <> 41 THEN RAISE EXCEPTION 'RLS policy count mismatch'; END IF;
 IF to_regclass('public.account_provider_identity_unique') IS NULL THEN RAISE EXCEPTION 'missing provider index'; END IF;
 IF NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgname='plans_exactly_one_active_per_user' AND NOT tgisinternal) THEN
   RAISE EXCEPTION 'missing plan trigger'; END IF;
END $$;
SQL
  echo "PASS: guarded npm migration pass $pass, expected journal and custom SQL objects"
done
echo 'PASS: actual backend npm workflow in disposable PostgreSQL 17'
