#!/usr/bin/env bash
# Disposable-only #197 Test journal commit and negative-case checks.
set -Eeuo pipefail
[[ $# -eq 0 ]] || { echo 'No arguments accepted' >&2; exit 2; }
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
fixture="$root/backend/scripts/migration_recovery"
migrations="$root/backend/drizzle/migrations"
command -v docker >/dev/null || { echo 'Docker required' >&2; exit 2; }
container="sisukas197-testcommit-$$"
cleanup() { docker rm -f "$container" >/dev/null 2>&1 || true; }
trap cleanup EXIT
unset DATABASE_URL DIRECT_URL SUPABASE_DB_URL TEST_DATABASE_URL PRODUCTION_DATABASE_URL PGHOST PGPORT PGUSER PGPASSWORD PGDATABASE
docker run -d --name "$container" -e POSTGRES_PASSWORD=disposable-only postgres:17 >/dev/null
for i in $(seq 1 40); do
  docker exec "$container" pg_isready -U postgres -d postgres >/dev/null 2>&1 && break
  sleep 1
done
docker exec "$container" pg_isready -U postgres -d postgres >/dev/null
# Mounting the scripts read-only is necessary for psql's relative \ir include.
psql_file() {
  docker run --rm --network "container:$container" \
    -v "$fixture:/fixture:ro" -w /fixture \
    -e PGPASSWORD=disposable-only postgres:17 \
    psql -h 127.0.0.1 -U postgres -d postgres -X -v ON_ERROR_STOP=1 "$@"
}
sql() { docker exec -i "$container" psql -X -v ON_ERROR_STOP=1 -U postgres -d postgres "$@" -f -; }
query() { docker exec "$container" psql -XAt -v ON_ERROR_STOP=1 -U postgres -d postgres -c "$1"; }
sql < "$fixture/disposable_prerequisites.sql" >/dev/null
sql < "$migrations/0000_sisukas_baseline.sql" >/dev/null
sql < "$migrations/0001_provider_identity.sql" >/dev/null
sql < "$fixture/disposable_seed_data.sql" >/dev/null
before="$(sql -At < "$fixture/public_data_digest.sql" | tail -n 1)"
[[ "$before" =~ ^[0-9a-f]{32}$ ]] || { echo 'Missing before fingerprint' >&2; exit 1; }
# Use real TCP connection to disposable container and assert its actual server IP
# (127.0.0.1 inside the shared container network namespace).
common=(-v expected_database=postgres -v expected_role=postgres -v expected_server_address=127.0.0.1)
if psql_file "${common[@]}" -v test_adoption_approval=WRONG -f commit_test_adoption.sql >/dev/null 2>&1; then
  echo 'FAIL: bad authorization accepted' >&2; exit 1
fi
[[ "$(query "SELECT to_regclass('drizzle.__drizzle_migrations') IS NULL")" == t ]]
if psql_file -v expected_database=WRONG -v expected_role=postgres -v expected_server_address=127.0.0.1 \
    -v test_adoption_approval=COMMIT_SISUKAS_197_TEST_ONLY -f commit_test_adoption.sql >/dev/null 2>&1; then
  echo 'FAIL: wrong database identity accepted' >&2; exit 1
fi
[[ "$(query "SELECT to_regclass('drizzle.__drizzle_migrations') IS NULL")" == t ]]
echo '== Actual disposable PostgreSQL connection identity =='

psql_file -At -c "
SELECT
    'database=' || current_database(),
    'role=' || current_user,
    'server_address=' ||
        COALESCE(inet_server_addr()::text, 'local_socket'),
    'server_port=' ||
        COALESCE(inet_server_port()::text, 'null');
"
echo '== Commit canonical Test markers in disposable PostgreSQL only =='
psql_file "${common[@]}" -v test_adoption_approval=COMMIT_SISUKAS_197_TEST_ONLY -f commit_test_adoption.sql
psql_file -f verify_test_adoption.sql >/dev/null
[[ "$before" == "$(sql -At < "$fixture/public_data_digest.sql" | tail -n 1)" ]]
if psql_file "${common[@]}" -v test_adoption_approval=COMMIT_SISUKAS_197_TEST_ONLY -f commit_test_adoption.sql >/dev/null 2>&1; then
  echo 'FAIL: repeated adoption accepted' >&2; exit 1
fi
psql_file -f verify_test_adoption.sql >/dev/null
[[ "$before" == "$(sql -At < "$fixture/public_data_digest.sql" | tail -n 1)" ]]
echo 'PASS: disposable Test commit, postflight, data invariance and failure cases'
