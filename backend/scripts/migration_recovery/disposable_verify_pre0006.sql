\set ON_ERROR_STOP on
-- Abort if candidate didn't install exactly the expected public tables.
DO $$
DECLARE actual int;
BEGIN
  SELECT count(*) INTO actual FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
  WHERE n.nspname='public' AND c.relkind IN ('r','p');
  IF actual <> 12 THEN RAISE EXCEPTION 'expected 12 public tables, found %', actual; END IF;
  IF to_regclass('public.course_snapshots') IS NULL OR
     to_regclass('public.calendar_hidden_groups') IS NULL OR
     to_regclass('public.calendar_occurrence_overrides') IS NULL THEN
     RAISE EXCEPTION 'missing required application tables';
  END IF;
  IF to_regclass('public.account_provider_identity_unique') IS NOT NULL THEN
    RAISE EXCEPTION 'pre-0006 baseline unexpectedly contains provider identity index';
  END IF;
  IF to_regclass('public.plans_one_active_per_user') IS NULL THEN
    RAISE EXCEPTION 'missing active-plan unique index';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgname='plans_exactly_one_active_per_user' AND NOT tgisinternal) THEN
    RAISE EXCEPTION 'missing deferred active-plan trigger';
  END IF;
  SELECT count(*) INTO actual FROM pg_policies WHERE schemaname='public';
  IF actual <> 41 THEN RAISE EXCEPTION 'expected 41 RLS policies, found %', actual; END IF;
  SELECT count(*) INTO actual FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
  WHERE n.nspname='public' AND c.relkind IN ('r','p') AND c.relrowsecurity;
  IF actual <> 11 THEN RAISE EXCEPTION 'expected RLS on 11 tables, found %', actual; END IF;
END $$;
