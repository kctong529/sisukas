-- #197: Disposable PostgreSQL-only authorization smoke test.
-- Never execute this file against Test or Production: creates rows and grants.
-- The fixture role and privileges are artificial; only policy behavior is tested.
BEGIN;

-- The disposable prerequisites provide authenticated and auth.uid().
GRANT USAGE ON SCHEMA public, auth TO authenticated;
GRANT SELECT ON public."user", public.plans, public.verification TO authenticated;
GRANT INSERT ON public.plans TO authenticated;

-- PostgreSQL owner/privileged connection sees both fixture users.
INSERT INTO public."user" (id, name, email, updated_at) VALUES
 ('11111111-1111-4111-8111-111111111111','RLS A','rls-a@example.invalid',now()),
 ('22222222-2222-4222-8222-222222222222','RLS B','rls-b@example.invalid',now());
INSERT INTO public.plans (id,user_id,name,is_active) VALUES
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','11111111-1111-4111-8111-111111111111','A plan',true),
 ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','22222222-2222-4222-8222-222222222222','B plan',true);
DO $$ BEGIN
 IF (SELECT count(*) FROM public."user") <> 2 THEN RAISE EXCEPTION 'privileged view of users incomplete'; END IF;
 IF (SELECT count(*) FROM public.plans) <> 2 THEN RAISE EXCEPTION 'privileged view of plans incomplete'; END IF;
END $$;

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',true);
DO $$
DECLARE n integer; blocked boolean;
BEGIN
 IF auth.uid()::text <> '11111111-1111-4111-8111-111111111111' THEN RAISE EXCEPTION 'auth.uid() fixture failed'; END IF;
 SELECT count(*) INTO n FROM public."user";
 IF n <> 1 THEN RAISE EXCEPTION 'user SELECT policy leaked or hid records: %',n; END IF;
 SELECT count(*) INTO n FROM public.plans;
 IF n <> 1 THEN RAISE EXCEPTION 'plan SELECT policy leaked or hid records: %',n; END IF;
 SELECT count(*) INTO n FROM public.verification;
 IF n <> 0 THEN RAISE EXCEPTION 'verification deny-all policy failed'; END IF;
 blocked := false;
 BEGIN
   INSERT INTO public.plans(id,user_id,name,is_active) VALUES
    ('cccccccc-cccc-4ccc-8ccc-cccccccccccc','22222222-2222-4222-8222-222222222222','Forbidden',false);
 EXCEPTION WHEN insufficient_privilege THEN blocked := true;
 END;
 IF NOT blocked THEN RAISE EXCEPTION 'cross-user plan insert unexpectedly allowed'; END IF;
END $$;

-- Switching JWT subject must switch the visible partition.
SELECT set_config('request.jwt.claim.sub','22222222-2222-4222-8222-222222222222',true);
DO $$
DECLARE n integer;
BEGIN
 SELECT count(*) INTO n FROM public."user" WHERE id='11111111-1111-4111-8111-111111111111';
 IF n <> 0 THEN RAISE EXCEPTION 'user A visible to user B'; END IF;
 SELECT count(*) INTO n FROM public.plans WHERE user_id='22222222-2222-4222-8222-222222222222';
 IF n <> 1 THEN RAISE EXCEPTION 'user B plan not visible'; END IF;
END $$;

RESET ROLE;
ROLLBACK;
-- Nothing above persists, including the fixture grants and records.
SELECT 'PASS: disposable RLS behavior (owner, authenticated A/B, denied cross-user write)' AS result;
