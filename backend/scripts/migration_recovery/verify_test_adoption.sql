-- #197: Read-only post-adoption acceptance check for the canonical TEST journal.
-- No DDL or writes. Requires the complete Test post-0006 state.
-- The operator must independently verify the Supabase project identity before use.
\set ON_ERROR_STOP on
BEGIN TRANSACTION READ ONLY;
SET LOCAL statement_timeout = '15s';
SET LOCAL lock_timeout = '3s';
DO $verify$
DECLARE
    migration_rows integer;
    table_rows integer;
    policy_rows integer;
    rls_rows integer;
    idx_def text;
BEGIN
    IF current_setting('server_version_num')::integer / 10000 <> 17 THEN
        RAISE EXCEPTION 'Expected PostgreSQL 17';
    END IF;
    IF to_regclass('drizzle.__drizzle_migrations') IS NULL THEN
        RAISE EXCEPTION 'Canonical Drizzle journal is absent';
    END IF;
    SELECT count(*) INTO migration_rows FROM drizzle.__drizzle_migrations;
    IF migration_rows <> 2 THEN
        RAISE EXCEPTION 'Expected exactly two canonical Test journal records, got %', migration_rows;
    END IF;
    IF NOT EXISTS (
        SELECT 1 FROM drizzle.__drizzle_migrations
        WHERE created_at = 1795000000000
          AND hash = 'bd37dd5f08278ed6f0b09f5af2b762aac7a297b8b709179ff8820147e393b37b'
    ) OR NOT EXISTS (
        SELECT 1 FROM drizzle.__drizzle_migrations
        WHERE created_at = 1795000001000
          AND hash = '8ff204e53f17239004878589bb57134d9e220a6736ffd51741df8c4d1088cd16'
    ) THEN
        RAISE EXCEPTION 'Canonical Test journal hash or timestamp mismatch';
    END IF;
    SELECT count(*) INTO table_rows FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
      WHERE n.nspname='public' AND c.relkind IN ('r','p');
    SELECT count(*) INTO policy_rows FROM pg_policies WHERE schemaname='public';
    SELECT count(*) INTO rls_rows FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
      WHERE n.nspname='public' AND c.relkind IN ('r','p') AND c.relrowsecurity;
    IF table_rows <> 12 OR policy_rows <> 41 OR rls_rows <> 11 THEN
        RAISE EXCEPTION 'Schema security surface changed: tables %, policies %, RLS tables %', table_rows, policy_rows, rls_rows;
    END IF;
    SELECT indexdef INTO idx_def FROM pg_indexes
      WHERE schemaname='public' AND tablename='account' AND indexname='account_provider_identity_unique';
    IF idx_def IS DISTINCT FROM
      'CREATE UNIQUE INDEX account_provider_identity_unique ON public.account USING btree (provider_id, account_id)' THEN
        RAISE EXCEPTION 'Provider identity unique index missing or changed';
    END IF;
    IF NOT EXISTS (
        SELECT 1 FROM pg_trigger
        WHERE tgrelid='public.plans'::regclass AND tgname='plans_exactly_one_active_per_user'
          AND tgdeferrable AND tginitdeferred AND NOT tgisinternal
    ) OR NOT EXISTS (
        SELECT 1 FROM pg_indexes WHERE schemaname='public' AND indexname='plans_one_active_per_user'
          AND indexdef='CREATE UNIQUE INDEX plans_one_active_per_user ON public.plans USING btree (user_id) WHERE (is_active = true)'
    ) THEN
        RAISE EXCEPTION 'Active-plan invariant is missing or changed';
    END IF;
    RAISE NOTICE 'PASS #197: read-only Test post-adoption verification (2 canonical markers, 12 tables, 41 policies, 11 RLS tables)';
END $verify$;
ROLLBACK;
