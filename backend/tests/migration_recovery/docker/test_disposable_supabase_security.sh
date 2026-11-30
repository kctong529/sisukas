#!/usr/bin/env bash
# #197: SQL authorization checks use an ephemeral Docker postgres:17 only.
set -Eeuo pipefail
[[ $# -eq 0 ]] || { echo 'No arguments accepted' >&2; exit 2; }
command -v docker >/dev/null || { echo 'Docker is required' >&2; exit 2; }
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
fixture="$root/backend/scripts/migration_recovery"
migrations="$root/backend/drizzle/migrations"
container="sisukas197-security-$$"
cleanup() { docker rm -f "$container" >/dev/null 2>&1 || true; }
trap cleanup EXIT
unset DATABASE_URL DIRECT_URL SUPABASE_DB_URL PGHOST PGPORT PGUSER PGPASSWORD PGDATABASE
docker run -d --name "$container" -e POSTGRES_PASSWORD=disposable-only postgres:17 >/dev/null
for attempt in $(seq 1 40); do
  if docker exec "$container" pg_isready -U postgres -d postgres >/dev/null 2>&1; then break; fi
  sleep 1
done
docker exec "$container" pg_isready -U postgres -d postgres >/dev/null
run_sql() { docker exec -i "$container" psql -X -v ON_ERROR_STOP=1 -U postgres -d postgres -f - < "$1"; }
echo '== Bootstrap disposable roles and canonical schema =='
run_sql "$fixture/disposable_prerequisites.sql" >/dev/null
run_sql "$migrations/0000_sisukas_baseline.sql" >/dev/null
run_sql "$migrations/0001_provider_identity.sql" >/dev/null
echo '== Compare security surface against expected baseline =='
docker exec -i "$container" psql -X -v ON_ERROR_STOP=1 -U postgres -d postgres <<'SQL'
DO $$ BEGIN
 IF (SELECT count(*) FROM pg_policies WHERE schemaname='public') <> 41 THEN
   RAISE EXCEPTION 'Expected 41 RLS policies'; END IF;
 IF (SELECT count(*) FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
     WHERE n.nspname='public' AND c.relkind='r' AND c.relrowsecurity) <> 11 THEN
   RAISE EXCEPTION 'Expected 11 RLS-enabled tables'; END IF;
 IF NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgname='plans_exactly_one_active_per_user' AND
     tgdeferrable AND tginitdeferred AND NOT tgisinternal) THEN
   RAISE EXCEPTION 'Missing deferrable plan invariant trigger'; END IF;
 IF to_regclass('public.account_provider_identity_unique') IS NULL THEN
   RAISE EXCEPTION 'Missing provider identity index'; END IF;
END $$;
SQL
echo '== Exercise authenticated user isolation and privileged access =='
run_sql "$fixture/disposable_rls_behavior.sql"
echo '== Produce read-only role/ACL/policy inventory for comparison =='
run_sql "$fixture/audit_supabase_security.sql" >/dev/null
echo 'PASS: disposable Supabase-compatible RLS behavior and read-only security inventory'
