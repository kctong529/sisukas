#!/usr/bin/env bash
# #197: DOCKER-ONLY Drizzle continuation proof. No shared database connections.
set -Eeuo pipefail
[[ $# -eq 0 ]] || { echo 'Usage: test_disposable_drizzle_continuation.sh' >&2; exit 2; }
command -v docker >/dev/null || { echo 'Docker required' >&2; exit 2; }
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
fixture="$root/backend/scripts/migration_recovery"
reference="$fixture/reference/production_pre0006.sql"
migration="$root/backend/drizzle/sql/0006_account_provider_identity_unique.sql"
[[ -f "$reference" && -f "$migration" ]] || { echo 'Missing pinned reference or 0006 migration' >&2; exit 2; }
work="$(mktemp -d)"
container="sisukas197-continuation-$$"
cleanup() { docker rm -f "$container" >/dev/null 2>&1 || true; rm -rf "$work"; }
trap cleanup EXIT
python3 "$fixture/prepare_continuation.py" --reference "$reference" --migration-0006 "$migration" --output "$work/migrations" > "$work/manifest-output.json"
# One postgres container, no published ports/volumes; Node shares its network namespace.
docker run -d --name "$container" -e POSTGRES_PASSWORD=disposable-only postgres:17 >/dev/null
for attempt in $(seq 1 40); do
  if docker exec "$container" pg_isready -U postgres -d postgres >/dev/null 2>&1; then break; fi
  sleep 1
done
docker exec "$container" pg_isready -U postgres -d postgres >/dev/null
run_sql() { docker exec -i "$container" psql -X -v ON_ERROR_STOP=1 -U postgres -d postgres -f - < "$1"; }
query_sql() { docker exec -i "$container" psql -X -v ON_ERROR_STOP=1 -U postgres -d postgres -f -; }
# Only isolated npm dependencies for exact Drizzle ORM family used by the app.
mkdir -p "$work/node"
cat > "$work/node/package.json" <<'JSON'
{"name":"sisukas-197-disposable-only","private":true,"version":"0.0.0","dependencies":{"drizzle-orm":"0.45.4","drizzle-kit":"0.31.8","pg":"8.16.3"}}
JSON
cp "$fixture/verify_continuation.cjs" "$work/node/verify_continuation.cjs"
# Fetch/install in disposable directory; never reads repository secrets or environment files.
docker run --rm --user "$(id -u):$(id -g)" --network "container:$container" \
  -v "$work/node:/work" \
  -w /work -e npm_config_cache=/work/.npm node:22-bookworm \
  sh -c 'npm install --ignore-scripts --no-audit --no-fund --save-exact >/dev/null && npm ls drizzle-orm drizzle-kit pg --depth=0'
node_run() {
  docker run --rm --user "$(id -u):$(id -g)" --network "container:$container" \
    -v "$work/node:/work" -v "$work/migrations:/migrations:ro" \
    -w /work node:22-bookworm node verify_continuation.cjs "$1" /migrations
}

# Verify fixtures *before* Drizzle is invoked, then write explicit disposable-only adoption markers.
seed_markers() {
  local scenario="$1"
  python3 - "$scenario" "$work/migrations/fixture-manifest.json" <<'PY' | query_sql
import json, sys
scenario, file = sys.argv[1:]
m = json.load(open(file))
rows = [('baseline', m['timestamps']['baseline'])]
if scenario == 'test':
    rows += [('provider_index', m['timestamps']['provider_index'])]
print('BEGIN;')
print('CREATE SCHEMA IF NOT EXISTS drizzle;')
print('CREATE TABLE IF NOT EXISTS drizzle.__drizzle_migrations (id serial PRIMARY KEY, hash text NOT NULL, created_at bigint);')
for label, stamp in rows:
    print(f"INSERT INTO drizzle.__drizzle_migrations (hash, created_at) VALUES ('{m['sha256'][label]}', {stamp});")
print('COMMIT;')
PY
}

for scenario in fresh production test; do
  echo "== #197 disposable Drizzle scenario: $scenario =="
  if [[ "$scenario" != fresh ]]; then
    run_sql "$fixture/disposable_prerequisites.sql"
    run_sql "$reference"
    run_sql "$fixture/disposable_verify_pre0006.sql"
    if [[ "$scenario" == production ]]; then
      run_sql "$fixture/disposable_production_journal.sql"
      docker exec -i "$container" psql -X -v ON_ERROR_STOP=1 -v expected_state=production_pre0006 -U postgres -d postgres -f - < "$fixture/inspect_historical_state.sql"
    else
      run_sql "$migration"
      run_sql "$fixture/disposable_verify_post0006.sql"
      docker exec -i "$container" psql -X -v ON_ERROR_STOP=1 -v expected_state=test_post0006 -U postgres -d postgres -f - < "$fixture/inspect_historical_state.sql"
    fi
    seed_markers "$scenario"
  else
    run_sql "$fixture/disposable_prerequisites.sql"
  fi
  node_run "$scenario"
  if [[ "$scenario" == production ]]; then
    echo '== Negative test: future watermark must not silently pass =='
    query_sql <<'SQL'
DROP TABLE public.sisukas_197_migration_probe;
INSERT INTO drizzle.__drizzle_migrations (hash, created_at)
VALUES ('disposable-conflicting-high-water-mark', 1800000009999);
SQL
    if node_run "$scenario" > "$work/negative.log" 2>&1; then
      echo 'FAIL: Drizzle erroneously accepted the conflicting journal' >&2
      exit 1
    fi
    grep -q 'Unexpected journal high-water mark' "$work/negative.log" || {
      cat "$work/negative.log" >&2
      echo 'FAIL: conflicting watermark rejection did not match expected guard' >&2
      exit 1
    }
    echo 'PASS: contradictory future watermark rejected by continuation assertions'
  fi
  # Reset database *only inside disposable container* between scenarios.
  if [[ "$scenario" != test ]]; then
    query_sql <<'SQL'
DROP SCHEMA IF EXISTS drizzle CASCADE;
DROP SCHEMA IF EXISTS public CASCADE;
DROP SCHEMA IF EXISTS auth CASCADE;
DROP ROLE IF EXISTS authenticated;
SQL
  fi
done

echo 'PASS: fresh, Production-like and Test-like Drizzle continuation, including reruns'
