#!/usr/bin/env bash
# #197: only an ephemeral Docker PostgreSQL container. No host ports, no database URLs.
set -Eeuo pipefail
[[ $# -eq 0 ]] || { echo 'Usage: test_disposable_canonical.sh' >&2; exit 2; }
command -v docker >/dev/null || { echo 'Docker is required' >&2; exit 2; }
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
fixture="$root/backend/scripts/migration_recovery"
migrations="$root/backend/drizzle/migrations"
work="$(mktemp -d)"
container="sisukas197-canonical-$$"
cleanup() { docker rm -f "$container" >/dev/null 2>&1 || true; rm -rf "$work"; }
trap cleanup EXIT
# Stop immediately if there is any attempt to redirect to a shared database.
unset DATABASE_URL DIRECT_URL SUPABASE_DB_URL PGHOST PGPORT PGUSER PGPASSWORD PGDATABASE
mkdir -p "$work/node"
cat > "$work/node/package.json" <<'JSON'
{"name":"sisukas-197-canonical-disposable","private":true,"version":"0.0.0","dependencies":{"drizzle-orm":"0.45.4","drizzle-kit":"0.31.8","pg":"8.16.3"}}
JSON
cp "$fixture/verify_canonical.cjs" "$work/node/verify_canonical.cjs"
docker run -d --name "$container" -e POSTGRES_PASSWORD=disposable-only postgres:17 >/dev/null
for attempt in $(seq 1 40); do
  if docker exec "$container" pg_isready -U postgres -d postgres >/dev/null 2>&1; then break; fi
  sleep 1
done
docker exec "$container" pg_isready -U postgres -d postgres >/dev/null
docker run --rm --user "$(id -u):$(id -g)" --network "container:$container" -v "$work/node:/work" -w /work -e npm_config_cache=/work/.npm node:22-bookworm \
  sh -c 'npm install --ignore-scripts --no-audit --no-fund --save-exact >/dev/null && npm ls drizzle-orm drizzle-kit pg --depth=0'
psql_run() { docker exec -i "$container" psql -X -v ON_ERROR_STOP=1 -U postgres -d postgres -f -; }
run_file() { psql_run < "$1"; }
node_run() {
 docker run --rm --user "$(id -u):$(id -g)" --network "container:$container" -v "$work/node:/work" \
   -v "$migrations:/migrations:ro" -w /work -e npm_config_cache=/work/.npm node:22-bookworm \
   node verify_canonical.cjs "$1" /migrations
}
seed_markers() {
 local scenario="$1"
 python3 - "$scenario" "$migrations/baseline-manifest.json" <<'PYTHON' | psql_run
import json,sys
scenario, file=sys.argv[1:]
m=json.load(open(file))
print('BEGIN;')
print('CREATE SCHEMA IF NOT EXISTS drizzle;')
print('CREATE TABLE IF NOT EXISTS drizzle.__drizzle_migrations (id serial PRIMARY KEY, hash text NOT NULL, created_at bigint);')
for migration in m['migrations'][:(2 if scenario=='test' else 1)]:
 print(f"INSERT INTO drizzle.__drizzle_migrations(hash,created_at) VALUES ('{migration['sha256']}',{migration['when']});")
print('COMMIT;')
PYTHON
}
fingerprint() {
 local action="$1"
 docker exec -i "$container" psql -X -v ON_ERROR_STOP=1 -U postgres -d postgres \
  -c "SET recovery.action='$action'" -f - < "$fixture/disposable_data_fingerprint.sql" >/dev/null
}
for scenario in fresh production test; do
 echo "== #197 canonical scenario: $scenario =="
 run_file "$fixture/disposable_prerequisites.sql" >/dev/null
 if [[ "$scenario" != fresh ]]; then
   run_file "$fixture/reference/production_pre0006.sql" >/dev/null
   if [[ "$scenario" == production ]]; then
     run_file "$fixture/disposable_production_journal.sql" >/dev/null
     docker exec -i "$container" psql -X -v ON_ERROR_STOP=1 -v expected_state=production_pre0006 -U postgres -d postgres -f - \
       < "$fixture/inspect_historical_state.sql" >/dev/null
   else
     run_file "$root/backend/drizzle/sql/0006_account_provider_identity_unique.sql" >/dev/null
     docker exec -i "$container" psql -X -v ON_ERROR_STOP=1 -v expected_state=test_post0006 -U postgres -d postgres -f - \
       < "$fixture/inspect_historical_state.sql" >/dev/null
   fi
   run_file "$fixture/disposable_seed_data.sql" >/dev/null
   fingerprint capture
   seed_markers "$scenario" >/dev/null
 fi
 node_run "$scenario"
 if [[ "$scenario" == fresh ]]; then
   run_file "$fixture/disposable_seed_data.sql" >/dev/null
   fingerprint capture
 fi
 fingerprint verify
 node_run "$scenario"
 fingerprint verify
 echo "PASS: $scenario application rows preserved across Drizzle rerun"
 if [[ "$scenario" != test ]]; then
   psql_run <<'SQL' >/dev/null
DROP SCHEMA IF EXISTS recovery_verification CASCADE;
DROP SCHEMA IF EXISTS drizzle CASCADE;
DROP SCHEMA IF EXISTS public CASCADE;
DROP SCHEMA IF EXISTS auth CASCADE;
DROP ROLE IF EXISTS authenticated;
SQL
 fi
done
echo 'PASS: canonical migration chain, populated adoption scenarios and idempotent reruns'
