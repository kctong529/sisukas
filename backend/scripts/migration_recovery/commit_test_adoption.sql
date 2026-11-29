-- #197: TEST ONLY. ONE-TIME journal adoption. This script COMMITS.
-- Execute only after independent Test project verification, fresh backup +
-- verified recovery route, a change freeze and explicit operator approval.
-- Never invoke as an automatic migration; Production is excluded.
\set ON_ERROR_STOP on
\if :{?test_adoption_approval}
\else
  \echo 'Missing -v test_adoption_approval=COMMIT_SISUKAS_197_TEST_ONLY'
  \quit 2
\endif
\if :{?expected_database}
\else
  \echo 'Missing -v expected_database=...'
  \quit 2
\endif
\if :{?expected_role}
\else
  \echo 'Missing -v expected_role=...'
  \quit 2
\endif
\if :{?expected_server_address}
\else
  \echo 'Missing -v expected_server_address=...'
  \quit 2
\endif
BEGIN;
SET LOCAL statement_timeout = '15s';
SET LOCAL lock_timeout = '3s';
SET LOCAL idle_in_transaction_session_timeout = '20s';
SELECT set_config('sisukas197.adoption_approval', :'test_adoption_approval', true);
SELECT set_config('sisukas197.expected_database', :'expected_database', true);
SELECT set_config('sisukas197.expected_role', :'expected_role', true);
SELECT set_config('sisukas197.expected_server_address', :'expected_server_address', true);
DO $preflight$
DECLARE
    index_def text;
    total bigint;
BEGIN
    IF current_setting('sisukas197.adoption_approval') <> 'COMMIT_SISUKAS_197_TEST_ONLY' THEN
        RAISE EXCEPTION 'Missing explicit Test journal adoption authorization';
    END IF;
    IF current_database() <> current_setting('sisukas197.expected_database')
       OR current_user <> current_setting('sisukas197.expected_role')
       OR coalesce(host(inet_server_addr()), 'local_socket') <> current_setting('sisukas197.expected_server_address') THEN
        RAISE EXCEPTION 'Database identity mismatch; refusing #197 Test adoption';
    END IF;
    IF current_setting('server_version_num')::integer / 10000 <> 17 THEN
        RAISE EXCEPTION 'Expected PostgreSQL 17';
    END IF;
    IF NOT pg_try_advisory_xact_lock(197, 10) THEN
        RAISE EXCEPTION 'Another #197 Test adoption holds the advisory lock';
    END IF;
    IF to_regclass('drizzle.__drizzle_migrations') IS NOT NULL THEN
        RAISE EXCEPTION 'Drizzle journal already exists; refusing to modify it';
    END IF;
    SELECT count(*) INTO total FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
      WHERE n.nspname='public' AND c.relkind IN ('r','p');
    IF total <> 12 THEN RAISE EXCEPTION 'Unexpected public table count: %', total; END IF;
    SELECT count(*) INTO total FROM pg_policies WHERE schemaname='public';
    IF total <> 41 THEN RAISE EXCEPTION 'Unexpected policy count: %', total; END IF;
    SELECT count(*) INTO total FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
      WHERE n.nspname='public' AND c.relkind IN ('r','p') AND c.relrowsecurity;
    IF total <> 11 THEN RAISE EXCEPTION 'Unexpected RLS table count: %', total; END IF;
    SELECT indexdef INTO index_def FROM pg_indexes
      WHERE schemaname='public' AND tablename='account' AND indexname='account_provider_identity_unique';
    IF index_def IS DISTINCT FROM
      'CREATE UNIQUE INDEX account_provider_identity_unique ON public.account USING btree (provider_id, account_id)' THEN
        RAISE EXCEPTION 'Provider identity unique index missing or changed';
    END IF;
    IF NOT EXISTS (
      SELECT 1 FROM pg_trigger WHERE tgrelid='public.plans'::regclass
        AND tgname='plans_exactly_one_active_per_user' AND tgdeferrable AND tginitdeferred
        AND NOT tgisinternal
    ) OR NOT EXISTS (
      SELECT 1 FROM pg_indexes WHERE schemaname='public'
        AND indexname='plans_one_active_per_user'
        AND indexdef='CREATE UNIQUE INDEX plans_one_active_per_user ON public.plans USING btree (user_id) WHERE (is_active = true)'
    ) THEN RAISE EXCEPTION 'Active-plan invariant is missing or changed'; END IF;
END $preflight$;
-- Only journal objects are created. No public schema or application data DML.
CREATE SCHEMA drizzle;
CREATE TABLE drizzle.__drizzle_migrations (
    id serial PRIMARY KEY,
    hash text NOT NULL,
    created_at bigint
);
INSERT INTO drizzle.__drizzle_migrations(hash, created_at)
VALUES
  ('bd37dd5f08278ed6f0b09f5af2b762aac7a297b8b709179ff8820147e393b37b', 1795000000000),
  ('8ff204e53f17239004878589bb57134d9e220a6736ffd51741df8c4d1088cd16', 1795000001000);
DO $check$
BEGIN
  IF (SELECT count(*) FROM drizzle.__drizzle_migrations) <> 2
     OR (SELECT count(*) FROM drizzle.__drizzle_migrations
          WHERE created_at=1795000000000
            AND hash='bd37dd5f08278ed6f0b09f5af2b762aac7a297b8b709179ff8820147e393b37b') <> 1
     OR (SELECT count(*) FROM drizzle.__drizzle_migrations
          WHERE created_at=1795000001000
            AND hash='8ff204e53f17239004878589bb57134d9e220a6736ffd51741df8c4d1088cd16') <> 1
  THEN RAISE EXCEPTION 'Canonical Test journal verification failed before commit'; END IF;
  RAISE NOTICE 'PASS #197: two canonical Test journal markers verified before commit';
END $check$;
COMMIT;
-- Separate, read-only session-level acceptance. A failure here MUST NOT be
-- treated as proof the prior COMMIT rolled back. Inspect outcome read-only.
\ir verify_test_adoption.sql
