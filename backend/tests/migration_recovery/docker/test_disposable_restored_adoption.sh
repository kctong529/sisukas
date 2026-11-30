#!/usr/bin/env bash
# Synthetic e2e test for Increment 8B. All containers ephemeral; no shared DB URLs.
set -Eeuo pipefail
[[ $# -eq 0 ]] || { echo 'No arguments accepted' >&2; exit 2; }
command -v docker >/dev/null || { echo 'Docker required' >&2; exit 2; }
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
fixture="$root/backend/scripts/migration_recovery"
unset DATABASE_URL DIRECT_URL SUPABASE_DB_URL PGHOST PGPORT PGUSER PGPASSWORD PGDATABASE
work="$(mktemp -d)"
container="sisukas197-adoption-source-$$"
cleanup() { docker rm -f "$container" >/dev/null 2>&1 || true; rm -rf "$work"; }
trap cleanup EXIT
docker run -d --name "$container" -e POSTGRES_PASSWORD=disposable-only postgres:17 >/dev/null
for attempt in $(seq 1 40); do
  if docker exec "$container" pg_isready -U postgres -d postgres >/dev/null 2>&1; then break; fi
  sleep 1
done
docker exec "$container" pg_isready -U postgres -d postgres >/dev/null
run_file() { docker exec -i "$container" psql -X -v ON_ERROR_STOP=1 -U postgres -d postgres -f - < "$1" >/dev/null; }
for state in production_pre0006 test_post0006; do
  echo "== Generate disposable $state scoped archive =="
  if [[ "$state" == test_post0006 ]]; then
    docker exec -i "$container" psql -X -v ON_ERROR_STOP=1 -U postgres -d postgres -f - <<'SQL' >/dev/null
DROP SCHEMA IF EXISTS drizzle CASCADE;
DROP SCHEMA IF EXISTS public CASCADE;
DROP SCHEMA IF EXISTS auth CASCADE;
DROP ROLE IF EXISTS authenticated;
SQL
  fi
  run_file "$fixture/disposable_prerequisites.sql"
  run_file "$fixture/reference/production_pre0006.sql"
  if [[ "$state" == production_pre0006 ]]; then
    run_file "$fixture/disposable_production_journal.sql"
  else
    run_file "$root/backend/drizzle/sql/0006_account_provider_identity_unique.sql"
  fi
  run_file "$fixture/disposable_seed_data.sql"
  if [[ "$state" == production_pre0006 ]]; then
    docker exec "$container" pg_dump -U postgres -d postgres -Fc -n public -n drizzle > "$work/$state.dump"
  else
    docker exec "$container" pg_dump -U postgres -d postgres -Fc -n public > "$work/$state.dump"
  fi
  bash "$fixture/rehearse_restored_adoption.sh" --dump "$work/$state.dump" --state "$state"
done
echo 'PASS: both disposable restored adoption scenarios'
