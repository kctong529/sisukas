#!/usr/bin/env bash
# #197: restore a locally supplied, scoped custom-format archive to isolated PostgreSQL.
# No live database connections, no migration adoption, no remote URL handling.
set -Eeuo pipefail
usage() {
  echo 'Usage: rehearse_local_restore.sh --dump /absolute/path/public-and-drizzle.dump --state production_pre0006|test_post0006' >&2
  exit 2
}
[[ $# -eq 4 && $1 == --dump && $3 == --state ]] || usage
dump="$2"; state="$4"
[[ "$state" == production_pre0006 || "$state" == test_post0006 ]] || usage
[[ -f "$dump" && -r "$dump" && -s "$dump" ]] || { echo 'Missing/unreadable/empty dump' >&2; exit 2; }
command -v docker >/dev/null || { echo 'Docker required' >&2; exit 2; }
[[ "$(docker info --format '{{.ServerVersion}}' 2>/dev/null)" != '' ]] || { echo 'Docker daemon unavailable' >&2; exit 2; }
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
fixture="$root/backend/scripts/migration_recovery"
# Keep inherited connection environment out of all subprocesses.
unset DATABASE_URL DIRECT_URL SUPABASE_DB_URL PGHOST PGPORT PGUSER PGPASSWORD PGDATABASE
container="sisukas197-restore-$$"
cleanup() { docker rm -f "$container" >/dev/null 2>&1 || true; }
trap cleanup EXIT
# No host port, no host-mounted volume and no connection to an external database.
docker run -d --name "$container" -e POSTGRES_PASSWORD=disposable-only postgres:17 >/dev/null
for attempt in $(seq 1 40); do
  if docker exec "$container" pg_isready -U postgres -d postgres >/dev/null 2>&1; then break; fi
  sleep 1
done
docker exec "$container" pg_isready -U postgres -d postgres >/dev/null
# Upload archive only into disposable container; no content is printed.
docker cp "$dump" "$container:/tmp/sisukas197.dump"
docker exec "$container" pg_restore --list /tmp/sisukas197.dump >/dev/null
# Fail on out-of-scope named SCHEMA entries; this is intentionally a scoped restore,
# not a complete Supabase backup or a security boundary for untrusted archives.
toc="$(docker exec "$container" pg_restore --list /tmp/sisukas197.dump)"
if grep -E '^[-0-9]+;.* SCHEMA - ' <<< "$toc" | grep -Ev ' SCHEMA - (public|drizzle)( |$)' >/dev/null; then
  echo 'Archive contains an unexpected schema. Expected only public and optional drizzle.' >&2
  exit 1
fi
if ! grep -E '^[-0-9]+;.* SCHEMA - public( |$)' <<< "$toc" >/dev/null; then
  echo 'Archive lacks public schema definition: use a scoped pg_dump -Fc archive' >&2
  exit 1
fi
psql_run() { docker exec -i "$container" psql -X -v ON_ERROR_STOP=1 -U postgres -d postgres -f -; }
psql_run < "$fixture/disposable_prerequisites.sql" >/dev/null
# No -C or --clean: the container is fresh; --no-owner/--no-acl intentional.
docker exec "$container" pg_restore --exit-on-error --no-owner --no-acl \
  -U postgres -d postgres /tmp/sisukas197.dump >/dev/null
docker exec -i "$container" psql -X -v ON_ERROR_STOP=1 \
  -v "expected_state=$state" -U postgres -d postgres -f - \
  < "$fixture/inspect_historical_state.sql" >/dev/null
# Read-only row inventory: no names, emails, tokens or application payloads printed.
psql_run <<'SQL'
BEGIN READ ONLY;
DO $$
DECLARE tab text; n bigint;
BEGIN
  FOREACH tab IN ARRAY ARRAY['user','account','plans','plan_instances',
    'course_grades','calendar_hidden_groups','calendar_occurrence_overrides'] LOOP
    EXECUTE format('SELECT count(*) FROM public.%I',tab) INTO n;
    RAISE NOTICE 'restored rows: % = %',tab,n;
  END LOOP;
END $$;
ROLLBACK;
SQL
echo "PASS: scoped $state backup restored and classified in disposable PostgreSQL 17"
