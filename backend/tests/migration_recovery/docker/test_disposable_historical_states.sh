#!/usr/bin/env bash
# #197: Docker-only historical state inspection. NO shared DB URLs.
set -Eeuo pipefail
[[ $# -eq 1 && "$1" = /* && -f "$1" ]] || { echo "Usage: $0 /absolute/path/to/production-baseline-CANDIDATE.sql" >&2; exit 2; }
candidate="$1"
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
fixture="$root/backend/scripts/migration_recovery"
migration="$root/backend/drizzle/sql/0006_account_provider_identity_unique.sql"
command -v docker >/dev/null || { echo 'Docker not found' >&2; exit 2; }
[[ -f "$migration" ]] || { echo 'Missing 0006 SQL' >&2; exit 2; }
python3 - "$candidate" <<'PY'
import sys
from pathlib import Path
sql = Path(sys.argv[1]).read_text()
required = ('-- CANDIDATE ONLY: #197.', 'CREATE SCHEMA public;',
            'CREATE TABLE public.account (', 'CREATE TABLE public.course_snapshots (',
            'ALTER TABLE public.account ENABLE ROW LEVEL SECURITY;')
if not all(token in sql for token in required) or 'CREATE UNIQUE INDEX account_provider_identity_unique' in sql:
    raise SystemExit('Refusing unreviewed candidate SQL')
PY
container="sisukas197-history-$$"
cleanup() { docker rm -f "$container" >/dev/null 2>&1 || true; }
trap cleanup EXIT
docker run -d --name "$container" -e POSTGRES_PASSWORD=disposable-only postgres:17 >/dev/null
for attempt in $(seq 1 40); do
    if docker exec "$container" pg_isready -U postgres -d postgres >/dev/null 2>&1; then break; fi
    sleep 1
done
docker exec "$container" pg_isready -U postgres -d postgres >/dev/null
run_sql() { docker exec -i "$container" psql -X -v ON_ERROR_STOP=1 -U postgres -d postgres -f - < "$1"; }
inspect() { docker exec -i "$container" psql -X -v ON_ERROR_STOP=1 -v "expected_state=$1" -U postgres -d postgres -f - < "$fixture/inspect_historical_state.sql"; }
expect_rejection() {
    local output
    if output="$(inspect "$1" 2>&1)"; then
        echo "FAIL: incorrectly accepted $1" >&2
        exit 1
    fi
    echo "Expected rejection for $1"
}

echo '== Bootstrap disposable Production pre-0006 schema =='
run_sql "$fixture/disposable_prerequisites.sql"
run_sql "$candidate"
run_sql "$fixture/disposable_verify_pre0006.sql"
run_sql "$fixture/disposable_production_journal.sql"
inspect production_pre0006
expect_rejection test_post0006

echo '== Simulate Test post-0006 state with missing journal =='
run_sql <(printf 'DROP SCHEMA drizzle CASCADE;\n')
run_sql "$migration"
run_sql "$fixture/disposable_verify_post0006.sql"
inspect test_post0006
expect_rejection production_pre0006

echo '== Reject unexpected journal state even when schema is correct =='
run_sql "$fixture/disposable_production_journal.sql"
expect_rejection test_post0006

 echo 'PASS: disposable Test/Production journal classifications and negative cases'
