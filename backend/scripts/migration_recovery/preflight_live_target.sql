-- #197: read-only identity and historical-state verification on a shared DB.
-- Usage: psql "$TEST_DATABASE_URL" -X -v ON_ERROR_STOP=1 \
--    -v expected_state=test_post0006 -f backend/scripts/migration_recovery/preflight_live_target.sql
-- IMPORTANT: confirm the endpoint from a second trusted source; server IP is not enough.
\set ON_ERROR_STOP on
\if :{?expected_state}
\else
  \echo 'Pass -v expected_state=test_post0006 or production_pre0006'
  \quit 2
\endif
\echo 'Expected historical state: ' :expected_state
\conninfo
BEGIN TRANSACTION READ ONLY;
SET LOCAL statement_timeout = '15s';
SET LOCAL lock_timeout = '3s';
SELECT current_database() AS database_name,
       current_user AS connected_role,
       inet_server_addr()::text AS server_address,
       inet_server_port() AS server_port,
       current_setting('server_version') AS postgres_version;
ROLLBACK;
-- Existing classifier starts its own READ ONLY transaction and rolls it back.
\ir inspect_historical_state.sql
