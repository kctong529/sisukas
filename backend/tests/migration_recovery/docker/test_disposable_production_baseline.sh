#!/usr/bin/env bash
# #238. The production SQL is exercised ONLY against ephemeral Docker PG17.
set -Eeuo pipefail
[[ $# -eq 0 ]] || { echo 'No arguments accepted' >&2; exit 2; }
command -v docker >/dev/null || { echo 'Docker required' >&2; exit 2; }
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
fixture="$root/backend/scripts/migration_recovery"
unset DATABASE_URL DIRECT_URL SUPABASE_DB_URL TEST_DB_URL PROD_DATABASE_URL PGHOST PGPORT PGUSER PGPASSWORD PGDATABASE
container="sisukas238-baseline-$$"
cleanup() { docker rm -f "$container" >/dev/null 2>&1 || true; }
trap cleanup EXIT
docker run -d --name "$container" -e POSTGRES_PASSWORD=disposable-only postgres:17 >/dev/null
for i in $(seq 1 40); do
  docker exec "$container" pg_isready -U postgres -d postgres >/dev/null 2>&1 && break
  sleep 1
done
docker exec "$container" pg_isready -U postgres -d postgres >/dev/null
sql() { docker exec -i "$container" psql -X -v ON_ERROR_STOP=1 -U postgres -d postgres -f - < "$1" >/dev/null; }
query() { docker exec "$container" psql -XAt -v ON_ERROR_STOP=1 -U postgres -d postgres -c "$1"; }
# Use TCP inside the disposable container network and verify a pinned address.
psql_file() {
  docker run --rm --network "container:$container" -v "$fixture:/fixture:ro" -w /fixture \
    -e PGPASSWORD=disposable-only postgres:17 \
    psql -h 127.0.0.1 -p 5432 -U postgres -d postgres -X -v ON_ERROR_STOP=1 "$@"
}
sql "$fixture/disposable_prerequisites.sql"
sql "$fixture/reference/production_pre0006.sql"
sql "$fixture/disposable_production_journal.sql"
sql "$fixture/disposable_seed_data.sql"
before="$(docker exec -i "$container" psql -XAt -v ON_ERROR_STOP=1 -U postgres -d postgres -f - < "$fixture/public_data_digest.sql" | tail -1)"
[[ "$before" =~ ^[0-9a-f]{32}$ ]]
base=(-v expected_database=postgres -v expected_role=postgres -v expected_server_address=127.0.0.1 -v expected_server_port=5432)
approve=(-v production_adoption_approval=COMMIT_SISUKAS_238_PRODUCTION_BASELINE_ONLY)
if psql_file "${base[@]}" -v production_adoption_approval=WRONG -f commit_production_baseline.sql >/dev/null 2>&1; then
  echo 'FAIL: wrong approval accepted' >&2; exit 1
fi
if psql_file -v expected_database=WRONG -v expected_role=postgres -v expected_server_address=127.0.0.1 -v expected_server_port=5432 "${approve[@]}" -f commit_production_baseline.sql >/dev/null 2>&1; then
  echo 'FAIL: wrong connection identity accepted' >&2; exit 1
fi
[[ "$(query 'SELECT count(*) FROM drizzle.__drizzle_migrations')" == 1 ]]
# Confirm full historical preflight before exercising any journal writes.
psql_file -v expected_state=production_pre0006 -f preflight_live_target.sql >/dev/null
psql_file "${base[@]}" "${approve[@]}" -f commit_production_baseline.sql >/dev/null
psql_file -f verify_production_baseline.sql >/dev/null
[[ "$(query 'SELECT count(*) FROM drizzle.__drizzle_migrations')" == 2 ]]
[[ "$(query 'SELECT count(*) FROM drizzle.__drizzle_migrations WHERE created_at=1795000001000')" == 0 ]]
[[ "$before" == "$(docker exec -i "$container" psql -XAt -v ON_ERROR_STOP=1 -U postgres -d postgres -f - < "$fixture/public_data_digest.sql" | tail -1)" ]]
if psql_file "${base[@]}" "${approve[@]}" -f commit_production_baseline.sql >/dev/null 2>&1; then
  echo 'FAIL: repeat adoption accepted' >&2; exit 1
fi
psql_file -f verify_production_baseline.sql >/dev/null
echo 'PASS #238: disposable Production baseline-only operation, refusal cases and data preservation'
