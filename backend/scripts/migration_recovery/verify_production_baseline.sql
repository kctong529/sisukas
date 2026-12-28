-- #238: independent READ-ONLY baseline-only Production journal postflight.
-- Before using, independently verify Supabase project identity.
\set ON_ERROR_STOP on
BEGIN TRANSACTION READ ONLY;
SET LOCAL statement_timeout = '15s';
SET LOCAL lock_timeout = '3s';
DO $verify$
DECLARE
  n int;
BEGIN
  IF current_setting('server_version_num')::int / 10000 <> 17 THEN
    RAISE EXCEPTION 'Expected PostgreSQL 17';
  END IF;
  IF to_regclass('drizzle.__drizzle_migrations') IS NULL THEN
    RAISE EXCEPTION 'Missing journal';
  END IF;
  SELECT count(*) INTO n FROM drizzle.__drizzle_migrations;
  IF n <> 2
     OR NOT EXISTS (SELECT 1 FROM drizzle.__drizzle_migrations WHERE id=1
       AND created_at=1769645984749 AND hash='b0a89b369ac699fb6f7f49e3c9c0ceab7b4123d94d12940d09d5495464a547ad')
     OR (SELECT count(*) FROM drizzle.__drizzle_migrations WHERE created_at=1795000000000
       AND hash='bd37dd5f08278ed6f0b09f5af2b762aac7a297b8b709179ff8820147e393b37b') <> 1
     OR EXISTS (SELECT 1 FROM drizzle.__drizzle_migrations WHERE created_at=1795000001000) THEN
    RAISE EXCEPTION 'Unexpected Production baseline-only journal state';
  END IF;
  SELECT count(*) INTO n FROM pg_policies WHERE schemaname='public';
  IF n <> 41 THEN RAISE EXCEPTION 'Security policies changed: %', n; END IF;
  SELECT count(*) INTO n FROM pg_class c JOIN pg_namespace ns ON ns.oid=c.relnamespace
    WHERE ns.nspname='public' AND c.relkind IN ('r','p') AND c.relrowsecurity;
  IF n <> 11 THEN RAISE EXCEPTION 'RLS table count changed: %', n; END IF;
  IF EXISTS (SELECT 1 FROM pg_indexes WHERE schemaname='public' AND indexname='account_provider_identity_unique') THEN
    RAISE EXCEPTION 'Provider identity index present unexpectedly';
  END IF;
  RAISE NOTICE 'PASS #238: Production baseline-only journal verified read-only; #218 pending';
END $verify$;
ROLLBACK;
