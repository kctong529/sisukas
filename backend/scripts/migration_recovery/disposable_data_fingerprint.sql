-- Capture and verify deterministic database row fingerprints across adoption/migrate.
-- -v action=capture|verify. Fixture only; do not execute in shared databases.
CREATE SCHEMA IF NOT EXISTS recovery_verification;
CREATE TABLE IF NOT EXISTS recovery_verification.fingerprint (
 id boolean PRIMARY KEY DEFAULT true CHECK (id), digest text NOT NULL
);
CREATE OR REPLACE FUNCTION recovery_verification.current_digest() RETURNS text LANGUAGE sql STABLE AS $$
 SELECT md5(
  (SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY t.id)::text,'[]') FROM public."user" t) ||
  (SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY t.id)::text,'[]') FROM public.account t) ||
  (SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY t.id)::text,'[]') FROM public.plans t) ||
  (SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY t.instance_id)::text,'[]') FROM public.plan_instances t) ||
  (SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY t.study_group_id)::text,'[]') FROM public.calendar_hidden_groups t) ||
  (SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY t.occurrence_key_hash)::text,'[]') FROM public.calendar_occurrence_overrides t) ||
  (SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY t.course_unit_id)::text,'[]') FROM public.course_grades t)
 );
$$;
DO $$
DECLARE mode text := current_setting('recovery.action', true);
BEGIN
 IF mode = 'capture' THEN
   IF EXISTS (SELECT 1 FROM recovery_verification.fingerprint) THEN
     RAISE EXCEPTION 'Fingerprint already captured';
   END IF;
   INSERT INTO recovery_verification.fingerprint(id,digest)
   VALUES (true,recovery_verification.current_digest());
 ELSIF mode = 'verify' THEN
   IF NOT EXISTS (SELECT 1 FROM recovery_verification.fingerprint
                  WHERE digest = recovery_verification.current_digest()) THEN
     RAISE EXCEPTION 'Application data changed during migration recovery';
   END IF;
 ELSE
   RAISE EXCEPTION 'Unknown recovery.action: %', mode;
 END IF;
END $$;
