#!/usr/bin/env bash
# Disposable-only integration verification of the rollback-only Test SQL.
set -Eeuo pipefail
[[ $# -eq 0 ]] || { echo 'No arguments accepted' >&2; exit 2; }
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
fixture="$root/backend/scripts/migration_recovery"
migrations="$root/backend/drizzle/migrations"
command -v docker >/dev/null || { echo 'Docker required' >&2; exit 2; }
container="sisukas197-rollback-$$"
cleanup() { docker rm -f "$container" >/dev/null 2>&1 || true; }
trap cleanup EXIT
# No host ports, externally provided connection URL, or persistent volumes.
unset DATABASE_URL DIRECT_URL TEST_DATABASE_URL PRODUCTION_DATABASE_URL PGHOST PGPORT PGUSER PGPASSWORD PGDATABASE
docker run -d --name "$container" -e POSTGRES_PASSWORD=disposable-only postgres:17 >/dev/null
for i in $(seq 1 40); do
  if docker exec "$container" pg_isready -U postgres -d postgres >/dev/null 2>&1; then break; fi
  sleep 1
done
docker exec "$container" pg_isready -U postgres -d postgres >/dev/null
sql() { docker exec -i "$container" psql -X -v ON_ERROR_STOP=1 -U postgres -d postgres "$@" -f -; }
sql < "$fixture/disposable_prerequisites.sql" >/dev/null
sql < "$migrations/0000_sisukas_baseline.sql" >/dev/null
sql < "$migrations/0001_provider_identity.sql" >/dev/null
sql -v expected_state=test_post0006 < "$fixture/inspect_historical_state.sql" >/dev/null
flags=(-v rollback_preview_test=YES_TEST_ROLLBACK_ONLY -v expected_database=postgres -v expected_role=postgres -v expected_server_address=local_socket)
echo '== Execute Test-only preview; transaction MUST roll back =='
sql "${flags[@]}" < "$fixture/preview_test_adoption_rollback.sql"
sql -v expected_state=test_post0006 < "$fixture/inspect_historical_state.sql" >/dev/null
if sql -v rollback_preview_test=YES_TEST_ROLLBACK_ONLY -v expected_database=wrong -v expected_role=postgres -v expected_server_address=local_socket < "$fixture/preview_test_adoption_rollback.sql" >/dev/null 2>&1; then
  echo 'FAIL: mismatched database identity accepted' >&2; exit 1
fi
if sql -v rollback_preview_test=WRONG -v expected_database=postgres -v expected_role=postgres -v expected_server_address=local_socket < "$fixture/preview_test_adoption_rollback.sql" >/dev/null 2>&1; then
  echo 'FAIL: incorrect approval token accepted' >&2; exit 1
fi
# Unexpected existing journal must be rejected, with no alterations.
sql < "$fixture/disposable_production_journal.sql" >/dev/null
before="$(docker exec "$container" psql -XAt -U postgres -d postgres -c 'SELECT md5(string_agg(id::text || hash || created_at::text, chr(10) ORDER BY id)) FROM drizzle.__drizzle_migrations')"
if sql "${flags[@]}" < "$fixture/preview_test_adoption_rollback.sql" >/dev/null 2>&1; then
  echo 'FAIL: existing journal accepted' >&2; exit 1
fi
after="$(docker exec "$container" psql -XAt -U postgres -d postgres -c 'SELECT md5(string_agg(id::text || hash || created_at::text, chr(10) ORDER BY id)) FROM drizzle.__drizzle_migrations')"
[[ "$before" == "$after" ]] || { echo 'Existing journal was modified' >&2; exit 1; }
echo 'PASS: rollback-only Test preview and rejection cases in disposable PostgreSQL 17'
