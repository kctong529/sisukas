#!/usr/bin/env bash
# Real Drizzle Kit continuation test: 0002, 0003, custom SQL, fresh PG17 apply and rerun.
set -Eeuo pipefail
command -v docker >/dev/null || { echo 'Docker required' >&2; exit 2; }
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
backend="$root/backend"
work="$(mktemp -d)"
container="sisukas197-append-$$"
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
{"name":"sisukas-append-probe","private":true,"version":"0.0.0","scripts":{"db:generate":"node scripts/migration_recovery/guard_db.cjs generate","db:migrate":"node scripts/migration_recovery/guard_db.cjs migrate","db:generate:custom":"node scripts/migration_recovery/guard_db.cjs generate-custom"},"dependencies":{"drizzle-orm":"0.45.4","drizzle-kit":"0.31.8","pg":"8.16.3"}}
JSON
docker run -d --name "$container" -e POSTGRES_PASSWORD=disposable-only postgres:17 >/dev/null
for i in $(seq 1 40); do
  if docker exec "$container" pg_isready -U postgres -d postgres >/dev/null 2>&1; then break; fi
  sleep 1
done
docker exec "$container" pg_isready -U postgres -d postgres >/dev/null
# Fresh PG17 needs Supabase-compatible auth schema preconditions.
docker exec -i "$container" psql -X -v ON_ERROR_STOP=1 -U postgres -d postgres -f - < "$backend/scripts/migration_recovery/disposable_prerequisites.sql" >/dev/null
node_run() {
  docker run --rm --network "container:$container" -v "$work/backend:/work" -w /work \
    -e npm_config_cache=/work/.npm node:22-bookworm sh -c "$1"
}
node_run 'npm install --ignore-scripts --no-audit --no-fund --save-exact >/dev/null'
cat >> "$work/backend/src/db/schema.ts" <<'TS'
export const sisukas197AppendOne = pgTable('sisukas_197_append_one', { id: text('id').primaryKey() });
TS
node_run 'npm run db:generate'
# The recovered baseline clears search_path. Generated migrations must reset
# it, otherwise bare CREATE TABLE fails on fresh databases in the same run.
grep -q '^SET search_path TO public;' "$work/backend/drizzle/migrations/0002_"*.sql
cat >> "$work/backend/src/db/schema.ts" <<'TS'
export const sisukas197AppendTwo = pgTable('sisukas_197_append_two', { id: text('id').primaryKey() });
TS
node_run 'npm run db:generate'
# Custom migrations must join the same Drizzle journal, not a parallel SQL directory.
node_run 'npm run db:generate:custom -- review_policy'
custom="$(find "$work/backend/drizzle/migrations" -maxdepth 1 -name '0004_*.sql' -print -quit)"
[[ -n "$custom" ]] || { echo 'Custom migration missing' >&2; exit 1; }
# Drizzle Kit's custom placeholder may not end with a newline. Without the
# initial newline, CREATE TABLE is appended to the placeholder's SQL comment
# and Drizzle records a successful migration without creating the table.
printf '\n%s\n' 'CREATE TABLE public.sisukas_197_custom_probe(id text PRIMARY KEY);' >> "$custom"
# Ensure the actual statement starts on its own line, never inside a comment.
grep -qx 'CREATE TABLE public.sisukas_197_custom_probe(id text PRIMARY KEY);' "$custom"
grep -q '^SET search_path TO public;' "$work/backend/drizzle/migrations/0003_"*.sql
grep -q '^SET search_path TO public;' "$custom"

node_run 'SISUKAS_DISPOSABLE_DB=1 DATABASE_URL=postgresql://postgres:disposable-only@127.0.0.1:5432/postgres npm run db:migrate'
node_run 'SISUKAS_DISPOSABLE_DB=1 DATABASE_URL=postgresql://postgres:disposable-only@127.0.0.1:5432/postgres npm run db:migrate'
# Diagnose journal/object mismatches individually.  A generic exception hides
# whether the discrepancy is in Drizzle's recorded history or executed SQL.
echo '== Inspect disposable Drizzle journal and appended objects =='
docker exec "$container" psql -X -v ON_ERROR_STOP=1 -U postgres -d postgres \
  -c 'SELECT id, created_at, left(hash, 16) AS hash_prefix FROM drizzle.__drizzle_migrations ORDER BY id;' \
  -c "SELECT to_regclass('public.sisukas_197_append_one') AS appended_one, to_regclass('public.sisukas_197_append_two') AS appended_two, to_regclass('public.sisukas_197_custom_probe') AS custom_probe;"
docker exec -i "$container" psql -X -v ON_ERROR_STOP=1 -U postgres -d postgres <<'SQL'
DO $$
DECLARE n integer;
BEGIN
  SELECT count(*) INTO n FROM drizzle.__drizzle_migrations;
  IF n <> 5 THEN
    RAISE EXCEPTION 'Expected 5 journal entries (baseline 2 + appended 3); found %', n;
  END IF;
  IF to_regclass('public.sisukas_197_append_one') IS NULL THEN
    RAISE EXCEPTION 'Missing appended table one';
  END IF;
  IF to_regclass('public.sisukas_197_append_two') IS NULL THEN
    RAISE EXCEPTION 'Missing appended table two';
  END IF;
  IF to_regclass('public.sisukas_197_custom_probe') IS NULL THEN
    RAISE EXCEPTION 'Missing custom SQL table';
  END IF;
END $$;
SQL
node_run 'npm run db:generate'
echo 'PASS: third/fourth migrations, custom SQL, rerun and subsequent no-op generation'
