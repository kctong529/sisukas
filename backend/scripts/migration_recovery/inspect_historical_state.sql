-- #197: READ-ONLY journal and schema state classification.
-- Usage: psql -X -v ON_ERROR_STOP=1 -v expected_state=production_pre0006|test_post0006 -f ...
-- This file NEVER creates/repairs Drizzle journal records.
\set ON_ERROR_STOP on
\if :{?expected_state}
\else
  \echo 'ERROR: pass -v expected_state=production_pre0006 or test_post0006'
  \quit 2
\endif
BEGIN TRANSACTION READ ONLY;
SET LOCAL statement_timeout = '15s';
SET LOCAL lock_timeout = '3s';
SELECT set_config('sisukas197.expected_state', :'expected_state', true);
DO $inspect$
DECLARE
    wanted text := current_setting('sisukas197.expected_state');
    is_test boolean;
    index_def text;
    journal_rows bigint;
    journal_id integer;
    journal_hash text;
    journal_timestamp bigint;
    n bigint;
BEGIN
    IF wanted NOT IN ('production_pre0006', 'test_post0006') THEN
        RAISE EXCEPTION 'Unsupported #197 expected_state: %', wanted;
    END IF;
    is_test := wanted = 'test_post0006';

    SELECT count(*) INTO n
    FROM pg_class c JOIN pg_namespace ns ON ns.oid = c.relnamespace
    WHERE ns.nspname = 'public' AND c.relkind IN ('r', 'p');
    IF n <> 12 THEN RAISE EXCEPTION 'Expected 12 public tables, found %', n; END IF;
    IF to_regclass('public.course_snapshots') IS NULL OR
       to_regclass('public.calendar_hidden_groups') IS NULL OR
       to_regclass('public.calendar_occurrence_overrides') IS NULL OR
       to_regclass('public.account') IS NULL THEN
        RAISE EXCEPTION 'Required application tables missing';
    END IF;

    SELECT count(*) INTO n FROM pg_policies WHERE schemaname = 'public';
    IF n <> 41 THEN RAISE EXCEPTION 'Expected 41 RLS policies, found %', n; END IF;
    SELECT count(*) INTO n
    FROM pg_class c JOIN pg_namespace ns ON ns.oid = c.relnamespace
    WHERE ns.nspname = 'public' AND c.relkind IN ('r', 'p') AND c.relrowsecurity;
    IF n <> 11 THEN RAISE EXCEPTION 'Expected 11 RLS enabled tables, found %', n; END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_indexes WHERE schemaname='public' AND indexname='plans_one_active_per_user'
       AND indexdef='CREATE UNIQUE INDEX plans_one_active_per_user ON public.plans USING btree (user_id) WHERE (is_active = true)') THEN
       RAISE EXCEPTION 'Active-plan index differs';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_trigger t JOIN pg_class c ON c.oid=t.tgrelid
      WHERE c.oid='public.plans'::regclass AND t.tgname='plans_exactly_one_active_per_user'
        AND t.tgdeferrable AND t.tginitdeferred AND NOT t.tgisinternal) THEN
       RAISE EXCEPTION 'Deferred active-plan trigger missing';
    END IF;

    SELECT indexdef INTO index_def FROM pg_indexes
    WHERE schemaname='public' AND tablename='account' AND indexname='account_provider_identity_unique';
    IF is_test THEN
        IF index_def IS DISTINCT FROM
            'CREATE UNIQUE INDEX account_provider_identity_unique ON public.account USING btree (provider_id, account_id)' THEN
            RAISE EXCEPTION 'Test requires exact post-0006 index';
        END IF;
    ELSIF index_def IS NOT NULL THEN
        RAISE EXCEPTION 'Production pre-0006 must not have provider identity index';
    END IF;

    IF is_test THEN
        IF to_regclass('drizzle.__drizzle_migrations') IS NOT NULL THEN
            RAISE EXCEPTION 'Test historical state requires absent Drizzle journal';
        END IF;
    ELSE
        IF to_regclass('drizzle.__drizzle_migrations') IS NULL THEN
            RAISE EXCEPTION 'Production historical state requires Drizzle journal';
        END IF;
        -- Check table columns explicitly before dynamic SELECT.
        SELECT count(*) INTO n FROM information_schema.columns
        WHERE table_schema='drizzle' AND table_name='__drizzle_migrations'
          AND ((column_name='id' AND data_type='integer') OR
               (column_name='hash' AND data_type='text') OR
               (column_name='created_at' AND data_type='bigint'));
        IF n <> 3 THEN RAISE EXCEPTION 'Unexpected Drizzle journal column structure'; END IF;
        EXECUTE 'SELECT count(*), min(id), min(hash), min(created_at) FROM drizzle.__drizzle_migrations'
        INTO journal_rows, journal_id, journal_hash, journal_timestamp;
        IF journal_rows <> 1 OR journal_id <> 1 OR
           journal_hash IS DISTINCT FROM 'b0a89b369ac699fb6f7f49e3c9c0ceab7b4123d94d12940d09d5495464a547ad' OR
           journal_timestamp IS DISTINCT FROM 1769645984749 THEN
            RAISE EXCEPTION 'Unexpected Production journal history; refusing adoption';
        END IF;
    END IF;
    RAISE NOTICE 'PASS #197: % historical state verified read-only', wanted;
END $inspect$;
ROLLBACK;
