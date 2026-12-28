-- #238: ONE-TIME Production baseline journal adoption. THIS FILE COMMITS.
-- Never run via CI, the normal migrator, or without the separately approved
-- Production change window, verified recovery plan and isolated rehearsal.
-- Required psql variables: production_adoption_approval, expected_database,
-- expected_role, expected_server_address, expected_server_port.
\set ON_ERROR_STOP on
\if :{?production_adoption_approval}
\else
  \echo 'Missing production_adoption_approval'
  \quit 2
\endif
\if :{?expected_database}
\else
  \echo 'Missing expected_database'
  \quit 2
\endif
\if :{?expected_role}
\else
  \echo 'Missing expected_role'
  \quit 2
\endif
\if :{?expected_server_address}
\else
  \echo 'Missing expected_server_address'
  \quit 2
\endif
\if :{?expected_server_port}
\else
  \echo 'Missing expected_server_port'
  \quit 2
\endif
BEGIN;
SET LOCAL statement_timeout = '15s';
SET LOCAL lock_timeout = '3s';
SET LOCAL idle_in_transaction_session_timeout = '20s';
SELECT set_config('sisukas238.approval', :'production_adoption_approval', true);
SELECT set_config('sisukas238.database', :'expected_database', true);
SELECT set_config('sisukas238.role', :'expected_role', true);
SELECT set_config('sisukas238.address', :'expected_server_address', true);
SELECT set_config('sisukas238.port', :'expected_server_port', true);
DO $guard$
DECLARE
  n integer;
BEGIN
  IF current_setting('sisukas238.approval') <> 'COMMIT_SISUKAS_238_PRODUCTION_BASELINE_ONLY' THEN
    RAISE EXCEPTION 'Missing separate Production baseline adoption approval';
  END IF;
  IF current_database() <> current_setting('sisukas238.database')
     OR current_user <> current_setting('sisukas238.role')
     OR COALESCE(host(inet_server_addr()), 'local_socket') <> current_setting('sisukas238.address')
     OR COALESCE(inet_server_port()::text, 'null') <> current_setting('sisukas238.port') THEN
    RAISE EXCEPTION 'Production connection identity mismatch';
  END IF;
  IF current_setting('server_version_num')::int / 10000 <> 17 THEN
    RAISE EXCEPTION 'Expected PostgreSQL 17';
  END IF;
  IF NOT pg_try_advisory_xact_lock(238, 0) THEN
    RAISE EXCEPTION 'Another baseline adoption holds the advisory lock';
  END IF;
  IF to_regclass('drizzle.__drizzle_migrations') IS NULL THEN
    RAISE EXCEPTION 'Historical Production Drizzle journal missing';
  END IF;
  -- The only allowed difference from the canonical baseline is journal metadata.
  SELECT count(*) INTO n FROM pg_class c JOIN pg_namespace s ON c.relnamespace=s.oid
    WHERE s.nspname='public' AND c.relkind IN ('r','p');
  IF n <> 12 THEN RAISE EXCEPTION 'Unexpected public table count: %', n; END IF;
  SELECT count(*) INTO n FROM pg_policies WHERE schemaname='public';
  IF n <> 41 THEN RAISE EXCEPTION 'Unexpected policy count: %', n; END IF;
  SELECT count(*) INTO n FROM pg_class c JOIN pg_namespace s ON c.relnamespace=s.oid
    WHERE s.nspname='public' AND c.relkind IN ('r','p') AND c.relrowsecurity;
  IF n <> 11 THEN RAISE EXCEPTION 'Unexpected RLS table count: %', n; END IF;
  IF (SELECT indexdef FROM pg_indexes WHERE schemaname='public' AND indexname='plans_one_active_per_user')
     IS DISTINCT FROM 'CREATE UNIQUE INDEX plans_one_active_per_user ON public.plans USING btree (user_id) WHERE (is_active = true)'
     OR NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgrelid='public.plans'::regclass
        AND tgname='plans_exactly_one_active_per_user' AND tgdeferrable AND tginitdeferred AND NOT tgisinternal) THEN
    RAISE EXCEPTION 'Active-plan invariant differs';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_indexes WHERE schemaname='public' AND indexname='account_provider_identity_unique') THEN
    RAISE EXCEPTION 'Provider identity index already present; #218 boundary';
  END IF;
END $guard$;
-- Serialize the journal check and append against other journal writers.
LOCK TABLE drizzle.__drizzle_migrations IN EXCLUSIVE MODE;
DO $history$
DECLARE
  n integer;
BEGIN
  SELECT count(*) INTO n FROM drizzle.__drizzle_migrations;
  IF n <> 1 OR NOT EXISTS (
    SELECT 1 FROM drizzle.__drizzle_migrations
    WHERE id=1 AND created_at=1769645984749
      AND hash='b0a89b369ac699fb6f7f49e3c9c0ceab7b4123d94d12940d09d5495464a547ad'
  ) THEN RAISE EXCEPTION 'Unexpected historical Production journal; refusing'; END IF;
END $history$;
INSERT INTO drizzle.__drizzle_migrations (hash, created_at)
VALUES ('bd37dd5f08278ed6f0b09f5af2b762aac7a297b8b709179ff8820147e393b37b',1795000000000);
DO $verify$
BEGIN
  IF (SELECT count(*) FROM drizzle.__drizzle_migrations) <> 2
     OR NOT EXISTS (SELECT 1 FROM drizzle.__drizzle_migrations WHERE id=1
       AND created_at=1769645984749 AND hash='b0a89b369ac699fb6f7f49e3c9c0ceab7b4123d94d12940d09d5495464a547ad')
     OR (SELECT count(*) FROM drizzle.__drizzle_migrations WHERE created_at=1795000000000
       AND hash='bd37dd5f08278ed6f0b09f5af2b762aac7a297b8b709179ff8820147e393b37b') <> 1
     OR EXISTS (SELECT 1 FROM drizzle.__drizzle_migrations WHERE created_at=1795000001000)
  THEN RAISE EXCEPTION 'Baseline-only journal postcheck failed before COMMIT'; END IF;
  RAISE NOTICE 'PASS #238: exactly original and canonical baseline marker, before COMMIT';
END $verify$;
COMMIT;
-- Independent new session verification is mandatory; not provided by this file.
