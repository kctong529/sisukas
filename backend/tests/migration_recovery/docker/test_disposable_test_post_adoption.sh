#!/usr/bin/env bash
# #197: Docker-only verification of the committed Test journal and negative cases.
set -Eeuo pipefail
[[ $# -eq 0 ]] || { echo 'No arguments accepted' >&2; exit 2; }
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
fixture="$root/backend/scripts/migration_recovery"
migrations="$root/backend/drizzle/migrations"
command -v docker >/dev/null || { echo 'Docker required' >&2; exit 2; }
command -v python3 >/dev/null || { echo 'Python 3 required' >&2; exit 2; }
container="sisukas197-postflight-$$"
cleanup() { docker rm -f "$container" >/dev/null 2>&1 || true; }
trap cleanup EXIT
unset DATABASE_URL DIRECT_URL SUPABASE_DB_URL TEST_DATABASE_URL PRODUCTION_DATABASE_URL PGHOST PGPORT PGUSER PGPASSWORD PGDATABASE
docker run -d --name "$container" -e POSTGRES_PASSWORD=disposable-only postgres:17 >/dev/null
for i in $(seq 1 40); do
  if docker exec "$container" pg_isready -U postgres -d postgres >/dev/null 2>&1; then break; fi
  sleep 1
done
docker exec "$container" pg_isready -U postgres -d postgres >/dev/null
sql() { docker exec -i "$container" psql -X -v ON_ERROR_STOP=1 -U postgres -d postgres "$@" -f -; }
query() { docker exec "$container" psql -XAt -v ON_ERROR_STOP=1 -U postgres -d postgres -c "$1"; }
sql < "$fixture/disposable_prerequisites.sql" >/dev/null
sql < "$migrations/0000_sisukas_baseline.sql" >/dev/null
sql < "$migrations/0001_provider_identity.sql" >/dev/null
sql < "$fixture/disposable_seed_data.sql" >/dev/null
before="$(sql -At < "$fixture/public_data_digest.sql" | tail -n 1)"
[[ "$before" =~ ^[0-9a-f]{32}$ ]] || { echo "FAIL: missing before-data fingerprint" >&2; exit 1; }
manifest="$migrations/baseline-manifest.json"
baseline_hash="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["migrations"][0]["sha256"])' "$manifest")"
provider_hash="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["migrations"][1]["sha256"])' "$manifest")"
[[ "$baseline_hash" == bd37dd5f08278ed6f0b09f5af2b762aac7a297b8b709179ff8820147e393b37b ]] || exit 1
[[ "$provider_hash" == 8ff204e53f17239004878589bb57134d9e220a6736ffd51741df8c4d1088cd16 ]] || exit 1
if sql < "$fixture/verify_test_adoption.sql" >/dev/null 2>&1; then
  echo 'FAIL: pre-adoption database unexpectedly passed post-adoption verifier' >&2; exit 1
fi
echo '== Commit adoption markers only in disposable PostgreSQL =='
sql -v expected_state=test_post0006 -v baseline_hash="$baseline_hash" -v provider_hash="$provider_hash" < "$fixture/adopt_restored_state.sql" >/dev/null
sql < "$fixture/verify_test_adoption.sql"
sql < "$fixture/verify_test_adoption.sql" >/dev/null
after="$(sql -At < "$fixture/public_data_digest.sql" | tail -n 1)"
[[ "$after" =~ ^[0-9a-f]{32}$ ]] || { echo "FAIL: missing after-data fingerprint" >&2; exit 1; }
[[ "$before" == "$after" ]] || { echo 'FAIL: public application data changed' >&2; exit 1; }
echo '== Reject missing marker =='
query 'DELETE FROM drizzle.__drizzle_migrations WHERE created_at = 1795000001000' >/dev/null
if sql < "$fixture/verify_test_adoption.sql" >/dev/null 2>&1; then
  echo 'FAIL: missing canonical migration marker accepted' >&2; exit 1
fi
query "INSERT INTO drizzle.__drizzle_migrations (hash, created_at) VALUES ('$provider_hash', 1795000001000)" >/dev/null
echo '== Reject corrupted hash =='
query "UPDATE drizzle.__drizzle_migrations SET hash='corrupted' WHERE created_at=1795000000000" >/dev/null
if sql < "$fixture/verify_test_adoption.sql" >/dev/null 2>&1; then
  echo 'FAIL: corrupted journal hash accepted' >&2; exit 1
fi
query "UPDATE drizzle.__drizzle_migrations SET hash='$baseline_hash' WHERE created_at=1795000000000" >/dev/null
sql < "$fixture/verify_test_adoption.sql" >/dev/null
[[ "$before" == "$(sql -At < "$fixture/public_data_digest.sql" | tail -n 1)" ]] || exit 1
echo 'PASS: disposable committed Test journal postflight, data preservation, reruns and negative cases'
