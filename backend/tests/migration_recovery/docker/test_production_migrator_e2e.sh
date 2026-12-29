#!/usr/bin/env bash
# #238: Exercise the REAL Production migrator on disposable PostgreSQL 17 only.
# Never reads backend/production.env; no live DB URL or credential is inherited.
set -Eeuo pipefail

backend="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
[[ "${1:-}" == '--disposable-only' && $# -eq 1 ]] || {
  echo 'Usage: bash tests/migration_recovery/docker/test_production_migrator_e2e.sh --disposable-only' >&2
  exit 2
}
for cmd in docker openssl mktemp; do command -v "$cmd" >/dev/null || { echo "$cmd required" >&2; exit 2; }; done
[[ -d "$backend/node_modules/pg" && -d "$backend/node_modules/drizzle-orm" ]] || {
  echo 'Run npm ci inside backend/ before the disposable rehearsal' >&2; exit 2;
}
docker info >/dev/null 2>&1 || { echo 'Docker daemon unavailable' >&2; exit 2; }

# Generate an isolated, private Docker network and unique, disposable service identity.
tmp="$(mktemp -d)"
network="sisukas238-e2e-$$"
db="sisukas238-postgres-$$"
ref='abcdefghijklmnop' # deliberately NOT a real Supabase project ref
host="fixture-${ref}.invalid"
password='disposable-fixture-password-only'
cleanup() {
  docker rm -f "$db" >/dev/null 2>&1 || true
  docker network rm "$network" >/dev/null 2>&1 || true
  rm -rf "$tmp"
}
trap cleanup EXIT
mkdir -p "$tmp/backend/scripts" "$tmp/backend/drizzle" "$tmp/backend/node_modules"
cp -R "$backend/scripts/db" "$tmp/backend/scripts/"
cp -R "$backend/drizzle/migrations" "$tmp/backend/drizzle/"

# A short-lived CA signs a certificate for the disposable network alias.
openssl req -x509 -newkey rsa:2048 -nodes -days 1 \
  -subj '/CN=Sisukas disposable migration CA' \
  -keyout "$tmp/ca.key" -out "$tmp/ca.crt" >/dev/null 2>&1
openssl req -newkey rsa:2048 -nodes -subj "/CN=$host" \
  -keyout "$tmp/server.key" -out "$tmp/server.csr" >/dev/null 2>&1
printf 'subjectAltName=DNS:%s\nextendedKeyUsage=serverAuth\n' "$host" > "$tmp/server.ext"
openssl x509 -req -in "$tmp/server.csr" -CA "$tmp/ca.crt" -CAkey "$tmp/ca.key" \
  -CAcreateserial -out "$tmp/server.crt" -days 1 -extfile "$tmp/server.ext" >/dev/null 2>&1
cp "$tmp/ca.crt" "$tmp/backend/ca.crt"

docker network create --internal "$network" >/dev/null
docker run -d --name "$db" --network "$network" --network-alias "$host" \
  -e "POSTGRES_PASSWORD=$password" postgres:17 >/dev/null
for _ in $(seq 1 45); do
  if docker exec "$db" pg_isready -U postgres -d postgres >/dev/null 2>&1; then break; fi
  sleep 1
done
docker exec "$db" pg_isready -U postgres -d postgres >/dev/null
# TLS is enabled on the disposable server before any migration command.
docker cp "$tmp/server.key" "$db:/tmp/sisukas-server.key"
docker cp "$tmp/server.crt" "$db:/tmp/sisukas-server.crt"
docker exec -u 0 "$db" sh -c 'chown postgres:postgres /tmp/sisukas-server.*; chmod 600 /tmp/sisukas-server.key'
docker exec "$db" psql -X -v ON_ERROR_STOP=1 -U postgres -d postgres \
  -c "ALTER SYSTEM SET ssl = 'on'" \
  -c "ALTER SYSTEM SET ssl_cert_file = '/tmp/sisukas-server.crt'" \
  -c "ALTER SYSTEM SET ssl_key_file = '/tmp/sisukas-server.key'" >/dev/null
docker restart "$db" >/dev/null
for _ in $(seq 1 45); do
  if docker exec "$db" pg_isready -U postgres -d postgres >/dev/null 2>&1; then break; fi
  sleep 1
done
docker exec "$db" pg_isready -U postgres -d postgres >/dev/null

# Build a Production-like baseline with only synthetic data and its real SQL.
psql_fixture() { docker exec -i "$db" psql -X -v ON_ERROR_STOP=1 -U postgres -d postgres -f -; }
psql_fixture < "$backend/scripts/migration_recovery/disposable_prerequisites.sql" >/dev/null
psql_fixture < "$backend/drizzle/migrations/0000_sisukas_baseline.sql" >/dev/null
psql_fixture <<'SQL' >/dev/null
CREATE SCHEMA drizzle;
CREATE TABLE drizzle.__drizzle_migrations (
  id serial PRIMARY KEY, hash text NOT NULL, created_at bigint
);
INSERT INTO drizzle.__drizzle_migrations(hash, created_at) VALUES
('b0a89b369ac699fb6f7f49e3c9c0ceab7b4123d94d12940d09d5495464a547ad', 1769645984749),
('bd37dd5f08278ed6f0b09f5af2b762aac7a297b8b709179ff8820147e393b37b', 1795000000000);
SQL
ip="$(docker inspect -f "{{(index .NetworkSettings.Networks \"$network\").IPAddress}}" "$db")"
[[ "$ip" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo 'Cannot determine disposable server IP' >&2; exit 2; }
cat > "$tmp/backend/production.env" <<ENV
PROD_DATABASE_URL=postgresql://postgres:${password}@${host}:5432/postgres
SISUKAS_EXPECTED_PROD_HOST=${host}
SISUKAS_EXPECTED_PROD_PROJECT_REF=${ref}
SISUKAS_EXPECTED_PROD_SERVER=${ip}
SISUKAS_DB_TLS_CA_FILE=/work/ca.crt
ENV
chmod 600 "$tmp/backend/production.env"
# The Node container sees only the synthetic fixture and dependencies, not the
# developer's repository, application .env or actual Production configuration.
run_cli() {
  docker run --rm --network "$network" --read-only \
    -v "$tmp/backend:/work:ro" -v "$backend/node_modules:/work/node_modules:ro" \
    -w /work node:22 node scripts/db/remote-prod.cjs "$@"
}
assert_refused() {
  local output
  if output="$(run_cli "$@" 2>&1)"; then
    echo "FAIL: unexpectedly accepted $*" >&2; exit 1
  fi
  [[ "$output" == *'REFUSED'* ]] || { echo "FAIL: unexpected error: $output" >&2; exit 1; }
}

plan="$(run_cli plan)"
[[ "$plan" == *'pending 1'* && "$plan" == *'PENDING 0001_provider_identity'* ]] || {
  echo "FAIL: incorrect initial plan: $plan" >&2; exit 1
}
assert_refused verify
assert_refused apply 0001_provider_identity
# Incorrect checksum cannot authorize the migration.
assert_refused_with_env() {
  local output
  if output="$(docker run --rm --network "$network" --read-only \
    -v "$tmp/backend:/work:ro" -v "$backend/node_modules:/work/node_modules:ro" \
    -w /work -e "SISUKAS_PROD_REVIEWED_SQL_SHA256=$1" \
    -e "SISUKAS_PROD_BACKUP_SHA256=$(printf 'a%.0s' {1..64})" \
    -e SISUKAS_PROD_MIGRATION_APPROVAL=APPLY_PRODUCTION_0001_provider_identity \
    node:22 node scripts/db/remote-prod.cjs apply 0001_provider_identity 2>&1)"; then
    echo 'FAIL: incorrect reviewed checksum was accepted' >&2; exit 1
  fi
  [[ "$output" == *'REFUSED'* ]] || { echo "FAIL: unexpected error: $output" >&2; exit 1; }
}
assert_refused_with_env "$(printf '0%.0s' {1..64})"
sha="$(openssl dgst -sha256 "$backend/drizzle/migrations/0001_provider_identity.sql" | awk '{print $NF}')"
applied="$(docker run --rm --network "$network" --read-only \
  -v "$tmp/backend:/work:ro" -v "$backend/node_modules:/work/node_modules:ro" \
  -w /work -e "SISUKAS_PROD_REVIEWED_SQL_SHA256=$sha" \
  -e "SISUKAS_PROD_BACKUP_SHA256=$(printf 'a%.0s' {1..64})" \
  -e SISUKAS_PROD_MIGRATION_APPROVAL=APPLY_PRODUCTION_0001_provider_identity \
  node:22 node scripts/db/remote-prod.cjs apply 0001_provider_identity)"
[[ "$applied" == *'PASS: Production migration 0001_provider_identity recorded'* ]] || {
  echo "FAIL: migrator apply did not pass: $applied" >&2; exit 1
}
run_cli verify | grep -F 'PASS: Production journal matches reviewed canonical history' >/dev/null
assert_refused apply 0001_provider_identity
# Independent SQL postflight, not just the CLI journal check.
postflight="$(psql_fixture <<'SQL'
SELECT CASE WHEN
  (SELECT count(*) FROM drizzle.__drizzle_migrations) = 3
  AND (SELECT hash FROM drizzle.__drizzle_migrations WHERE created_at = 1795000001000) =
    '8ff204e53f17239004878589bb57134d9e220a6736ffd51741df8c4d1088cd16'
  AND to_regclass('public.account_provider_identity_unique') IS NOT NULL
THEN 'PASS_DISPOSABLE_POSTFLIGHT' ELSE 'FAIL_DISPOSABLE_POSTFLIGHT' END AS result;
SQL
)"
[[ "$postflight" == *'PASS_DISPOSABLE_POSTFLIGHT'* ]] || {
  echo "FAIL: independent postflight: $postflight" >&2; exit 1
}
echo 'PASS #238: disposable TLS Production migrator plan/refusal/apply/verify/repeat-refusal and independent SQL postflight'
