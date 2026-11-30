#!/usr/bin/env bash
# #197: disposable-only baseline validation; no connections to Test/Production.
set -Eeuo pipefail

usage() {
  echo "Usage: $0 /absolute/path/to/production-baseline-CANDIDATE.sql" >&2
  echo "Run from the application repository root; requires Docker and postgres:17 image." >&2
  exit 2
}
[[ $# -eq 1 ]] || usage
candidate="$1"
[[ "$candidate" = /* && -f "$candidate" ]] || usage
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
fixture="$root/backend/scripts/migration_recovery"
migration="$root/backend/drizzle/sql/0006_account_provider_identity_unique.sql"
[[ -f "$migration" ]] || { echo 'Missing 0006 SQL' >&2; exit 2; }
command -v docker >/dev/null || { echo 'Docker not found' >&2; exit 2; }

# Fail closed on obvious wrong inputs. The candidate must be a pg_dump-produced
# pre-0006 public-schema-only artifact, never a connection string or live dump.
python3 - "$candidate" <<'PY'
import sys
from pathlib import Path
sql = Path(sys.argv[1]).read_text()
required = (
    '-- CANDIDATE ONLY: #197.',
    'CREATE SCHEMA public;',
    'CREATE TABLE public.account (',
    'CREATE TABLE public.course_snapshots (',
    'ALTER TABLE public.account ENABLE ROW LEVEL SECURITY;',
)
if not all(s in sql for s in required):
    raise SystemExit('Refusing input: not the expected reviewed candidate')
if 'CREATE UNIQUE INDEX account_provider_identity_unique' in sql:
    raise SystemExit('Refusing input: candidate includes 0006')
PY

container="sisukas197-$$"
cleanup() { docker rm -f "$container" >/dev/null 2>&1 || true; }
trap cleanup EXIT

# No host port, no bind mount, disposable in-container PostgreSQL only.
docker run --rm -d --name "$container" -e POSTGRES_PASSWORD=disposable-only postgres:17 >/dev/null
for attempt in $(seq 1 40); do
  if docker exec "$container" pg_isready -U postgres -d postgres >/dev/null 2>&1; then break; fi
  sleep 1
done
docker exec "$container" pg_isready -U postgres -d postgres >/dev/null
run_sql() { docker exec -i "$container" psql -X -v ON_ERROR_STOP=1 -U postgres -d postgres -f - < "$1"; }

echo '== Install local Supabase-compatible SQL test prerequisites =='
run_sql "$fixture/disposable_prerequisites.sql"
echo '== Apply candidate pre-0006 public schema =='
run_sql "$candidate"
echo '== Validate baseline objects, policy counts and RLS =='
run_sql "$fixture/disposable_verify_pre0006.sql"
echo '== Apply actual reviewed standalone migration 0006 =='
run_sql "$migration"
echo '== Verify unique index and duplicate ownership rejection =='
run_sql "$fixture/disposable_verify_post0006.sql"
echo 'PASS: disposable baseline provisioning and 0006 constraint behavior'
