-- #197: TEST ONLY. Transactionally PREVIEW canonical journal adoption and ROLLBACK.
-- No live adoption or COMMIT path exists in this file.
-- Parameters must be independently reviewed; SQL identity fields alone do not
-- establish Supabase project identity. Do not execute against Production.
\set ON_ERROR_STOP on
\if :{?rollback_preview_test}
\else
  \echo 'Missing -v rollback_preview_test=YES_TEST_ROLLBACK_ONLY'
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
  \echo 'Missing -v expected_server_address=... (local_socket in disposable Docker)'
  \quit 2
\endif
BEGIN;
SET LOCAL statement_timeout = '15s';
SET LOCAL lock_timeout = '3s';
SET LOCAL idle_in_transaction_session_timeout = '20s';
SELECT set_config('sisukas197.preview_token', :'rollback_preview_test', true);
SELECT set_config('sisukas197.expected_database', :'expected_database', true);
SELECT set_config('sisukas197.expected_role', :'expected_role', true);
SELECT set_config('sisukas197.expected_server_address', :'expected_server_address', true);
DO $check$
DECLARE
    index_def text;
    total bigint;
BEGIN
    IF current_setting('sisukas197.preview_token') <> 'YES_TEST_ROLLBACK_ONLY' THEN
        RAISE EXCEPTION 'Explicit Test-only rollback preview token required';
    END IF;
    IF current_database() <> current_setting('sisukas197.expected_database')
       OR current_user <> current_setting('sisukas197.expected_role')
       OR coalesce(inet_server_addr()::text, 'local_socket') <> current_setting('sisukas197.expected_server_address') THEN
        RAISE EXCEPTION 'Database identity mismatch; refusing #197 rollback preview';
    END IF;
    IF current_setting('server_version_num')::integer / 10000 <> 17 THEN
        RAISE EXCEPTION 'Expected PostgreSQL 17';
    END IF;
    -- This only models the Test historical state: post-0006, no Drizzle journal.
    IF to_regclass('drizzle.__drizzle_migrations') IS NOT NULL THEN
        RAISE EXCEPTION 'Drizzle journal already exists; Test preview must not modify it';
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
        RAISE EXCEPTION 'Test provider index does not match canonical post-0006 state';
    END IF;
    IF NOT EXISTS (
      SELECT 1 FROM pg_trigger WHERE tgrelid='public.plans'::regclass
      AND tgname='plans_exactly_one_active_per_user' AND tgdeferrable AND tginitdeferred
      AND NOT tgisinternal
    ) THEN RAISE EXCEPTION 'Deferred plan trigger missing'; END IF;
    IF NOT EXISTS (
      SELECT 1 FROM pg_indexes WHERE schemaname='public' AND indexname='plans_one_active_per_user'
      AND indexdef='CREATE UNIQUE INDEX plans_one_active_per_user ON public.plans USING btree (user_id) WHERE (is_active = true)'
    ) THEN RAISE EXCEPTION 'Active plan partial unique index mismatch'; END IF;
    IF NOT pg_try_advisory_xact_lock(197, 10) THEN
        RAISE EXCEPTION 'Another adoption preview holds the #197 advisory lock';
    END IF;
END $check$;
-- The following DDL is strictly inside the transaction that always rolls back.
CREATE SCHEMA IF NOT EXISTS drizzle;
CREATE TABLE drizzle.__drizzle_migrations (
    id serial PRIMARY KEY,
    hash text NOT NULL,
    created_at bigint
);
INSERT INTO drizzle.__drizzle_migrations(hash, created_at)
VALUES
  ('bd37dd5f08278ed6f0b09f5af2b762aac7a297b8b709179ff8820147e393b37b', 1795000000000),
  ('8ff204e53f17239004878589bb57134d9e220a6736ffd51741df8c4d1088cd16', 1795000001000);
DO $verify$
BEGIN
  IF (SELECT count(*) FROM drizzle.__drizzle_migrations) <> 2
     OR (SELECT count(*) FROM drizzle.__drizzle_migrations
          WHERE created_at=1795000000000
            AND hash='bd37dd5f08278ed6f0b09f5af2b762aac7a297b8b709179ff8820147e393b37b') <> 1
     OR (SELECT count(*) FROM drizzle.__drizzle_migrations
          WHERE created_at=1795000001000
            AND hash='8ff204e53f17239004878589bb57134d9e220a6736ffd51741df8c4d1088cd16') <> 1
  THEN RAISE EXCEPTION 'Preview markers do not match canonical migration sequence'; END IF;
  RAISE NOTICE 'PASS #197: Test canonical markers verified IN TRANSACTION; rolling back';
END $verify$;
ROLLBACK;
BEGIN TRANSACTION READ ONLY;
DO $post$
BEGIN
  IF to_regclass('drizzle.__drizzle_migrations') IS NOT NULL THEN
    RAISE EXCEPTION 'Journal exists after rollback';
  END IF;
  RAISE NOTICE 'PASS #197: Test rollback preview left no Drizzle journal';
END $post$;
ROLLBACK;
