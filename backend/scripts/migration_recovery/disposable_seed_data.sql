-- #197 disposable-only data preservation fixture. No shared database targets.
BEGIN;
INSERT INTO public."user" (id, name, email, updated_at) VALUES
 ('fixture-u1','Fixture One','fixture1@example.invalid',now()),
 ('fixture-u2','Fixture Two','fixture2@example.invalid',now());
INSERT INTO public.account (id, account_id, provider_id, user_id, updated_at)
 VALUES ('fixture-a1','identity-1','google','fixture-u1',now());
INSERT INTO public.plans (id,user_id,name,is_active) VALUES
 ('11111111-1111-4111-8111-111111111111','fixture-u1','Fixture plan',true);
INSERT INTO public.plan_instances (plan_id,instance_id) VALUES
 ('11111111-1111-4111-8111-111111111111','course-instance-1');
INSERT INTO public.calendar_hidden_groups (plan_id,course_offering_id,study_group_id)
 VALUES ('11111111-1111-4111-8111-111111111111','offering-1','group-1');
INSERT INTO public.calendar_occurrence_overrides
 (plan_id,course_offering_id,study_group_id,occurrence_key,occurrence_key_hash,visibility)
 VALUES ('11111111-1111-4111-8111-111111111111','offering-1','group-1',
 'fixture-key',encode(sha256(convert_to('fixture-key','UTF8')),'hex'),'hidden');
INSERT INTO public.course_grades (user_id,course_unit_id,grade) VALUES
 ('fixture-u1','course-unit-1',5);
COMMIT;
