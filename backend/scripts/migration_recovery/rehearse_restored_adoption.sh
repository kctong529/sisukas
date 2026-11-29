#!/usr/bin/env bash
# #197: adopt canonical migration history ONLY in a new, ephemeral Docker PG17.
# Reads a local scoped pg_dump archive. Never connects to a shared database.
set -Eeuo pipefail
usage() {
  echo 'Usage: rehearse_restored_adoption.sh --dump /absolute/path/archive.dump --state production_pre0006|test_post0006' >&2
  exit 2
}
[[ $# -eq 4 && $1 == --dump && $3 == --state ]] || usage
dump="$2"; state="$4"
[[ "$state" == production_pre0006 || "$state" == test_post0006 ]] || usage
[[ "$dump" == /* && -f "$dump" && -r "$dump" && -s "$dump" ]] || { echo 'A readable, nonempty absolute archive path is required' >&2; exit 2; }
command -v docker >/dev/null || { echo 'Docker is required' >&2; exit 2; }
command -v python3 >/dev/null || { echo 'Python 3 is required' >&2; exit 2; }
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
fixture="$root/backend/scripts/migration_recovery"
migrations="$root/backend/drizzle/migrations"
# Verify bytes against repository-pinned manifest BEFORE any journal writes.
read -r baseline_hash provider_hash < <(python3 - "$migrations" <<'PY'
import hashlib,json,pathlib,sys
p=pathlib.Path(sys.argv[1]); m=json.loads((p/'baseline-manifest.json').read_text())
assert len(m['migrations'])==2
assert [x['when'] for x in m['migrations']]==[1795000000000,1795000001000]
for x in m['migrations']:
    assert hashlib.sha256((p/(x['tag']+'.sql')).read_bytes()).hexdigest()==x['sha256']
print(*(x['sha256'] for x in m['migrations']))
PY
)
[[ -n "$baseline_hash" && -n "$provider_hash" ]] || { echo 'Canonical manifest verification failed' >&2; exit 1; }
unset DATABASE_URL DIRECT_URL SUPABASE_DB_URL PGHOST PGPORT PGUSER PGPASSWORD PGDATABASE
work="$(mktemp -d)"
container="sisukas197-adoption-$$"
cleanup() { docker rm -f "$container" >/dev/null 2>&1 || true; rm -rf "$work"; }
trap cleanup EXIT
# No host ports, volumes, or remote database endpoints.
docker run -d --name "$container" -e POSTGRES_PASSWORD=disposable-only postgres:17 >/dev/null
for attempt in $(seq 1 40); do
  if docker exec "$container" pg_isready -U postgres -d postgres >/dev/null 2>&1; then break; fi
  sleep 1
done
docker exec "$container" pg_isready -U postgres -d postgres >/dev/null
docker cp "$dump" "$container:/tmp/sisukas197.dump" >/dev/null
toc="$(docker exec "$container" pg_restore --list /tmp/sisukas197.dump)"
if grep -E '^[-0-9]+;.* SCHEMA - ' <<< "$toc" | grep -Ev ' SCHEMA - (public|drizzle)( |$)' >/dev/null; then
  echo 'Archive contains unexpected schema' >&2; exit 1
fi
grep -E '^[-0-9]+;.* SCHEMA - public( |$)' <<< "$toc" >/dev/null || { echo 'Missing public schema' >&2; exit 1; }
if [[ "$state" == production_pre0006 ]]; then
  grep -E '^[-0-9]+;.* SCHEMA - drizzle( |$)' <<< "$toc" >/dev/null || { echo 'Missing production journal schema' >&2; exit 1; }
else
  if grep -E '^[-0-9]+;.* SCHEMA - drizzle( |$)' <<< "$toc" >/dev/null; then
    echo 'Unexpected drizzle schema in Test archive' >&2; exit 1
  fi
fi
psql_run() { docker exec -i "$container" psql -X -v ON_ERROR_STOP=1 -U postgres -d postgres "$@" -f -; }
psql_run < "$fixture/disposable_prerequisites.sql" >/dev/null
docker exec "$container" pg_restore --exit-on-error --no-owner --no-acl -U postgres -d postgres /tmp/sisukas197.dump >/dev/null
psql_run -v "expected_state=$state" < "$fixture/inspect_historical_state.sql" >/dev/null
# Hash every row in all 12 public tables, including token-bearing tables. No data printed.
data_before="$(psql_run -A -t < "$fixture/public_data_digest.sql" | tail -1)"
[[ "$data_before" =~ ^[a-f0-9]{32}$ ]] || { echo 'Invalid application-data fingerprint' >&2; exit 1; }
# Capture original journal unchanged, including the actual historical hash.
journal_before="none"
if [[ "$state" == production_pre0006 ]]; then
  journal_before="$(docker exec "$container" psql -XAt -U postgres -d postgres -c \
    'SELECT md5(string_agg(id::text || chr(58) || hash || chr(58) || created_at::text, chr(10) ORDER BY id)) FROM drizzle.__drizzle_migrations')"
fi
echo "== Adopt markers in disposable restored $state database =="
psql_run -v "expected_state=$state" -v "baseline_hash=$baseline_hash" -v "provider_hash=$provider_hash" \
  < "$fixture/adopt_restored_state.sql" >/dev/null
# The original Production journal row remains exactly the same.
if [[ "$state" == production_pre0006 ]]; then
  journal_after="$(docker exec "$container" psql -XAt -U postgres -d postgres -c \
    'SELECT md5(string_agg(id::text || chr(58) || hash || chr(58) || created_at::text, chr(10) ORDER BY id)) FROM drizzle.__drizzle_migrations WHERE created_at=1769645984749')"
  [[ "$journal_before" == "$journal_after" ]] || { echo 'Historical Production record changed' >&2; exit 1; }
fi
# Test has already applied the provider index. Real Drizzle reruns must be no-ops.
# Production must NOT invoke the complete canonical migrator: 0001 is gated by #218.
if [[ "$state" == test_post0006 ]]; then
  mkdir -p "$work/node"
  cat > "$work/node/package.json" <<'JSON'
{"name":"sisukas-197-restored-adoption-disposable","private":true,"version":"0.0.0","dependencies":{"drizzle-orm":"0.45.4","pg":"8.16.3"}}
JSON
  cp "$fixture/verify_canonical.cjs" "$work/node/verify_canonical.cjs"
  docker run --rm --network "container:$container" -v "$work/node:/work" -w /work node:22-bookworm \
    sh -c 'npm install --ignore-scripts --no-audit --no-fund >/dev/null' >/dev/null
  for pass in 1 2; do
    docker run --rm --network "container:$container" -v "$work/node:/work" \
      -v "$migrations:/migrations:ro" -w /work node:22-bookworm \
      node verify_canonical.cjs test /migrations
  done
else
  # Confirm Production's provider index is absent and migration 0001 is pending.
  docker exec "$container" psql -XAt -U postgres -d postgres -c \
    "SELECT CASE WHEN to_regclass('public.account_provider_identity_unique') IS NULL AND (SELECT count(*) FROM drizzle.__drizzle_migrations WHERE created_at=1795000001000)=0 THEN 'PENDING' ELSE 'UNEXPECTED' END" \
    | grep -qx 'PENDING' || { echo 'Production provider migration boundary violated' >&2; exit 1; }
  echo 'PASS: Production 0001 remains pending; full migrator intentionally not invoked'
fi
data_after="$(psql_run -A -t < "$fixture/public_data_digest.sql" | tail -1)"
[[ "$data_before" == "$data_after" ]] || { echo 'Application row fingerprint changed' >&2; exit 1; }
# Fail if journal count/index boundary changed after the reruns.
expected_count=2
actual_count="$(docker exec "$container" psql -XAt -U postgres -d postgres -c 'SELECT count(*) FROM drizzle.__drizzle_migrations')"
[[ "$actual_count" == "$expected_count" ]] || { echo 'Unexpected adopted journal length' >&2; exit 1; }
echo "PASS: restored $state canonical adoption; all public table data preserved"
