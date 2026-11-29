\set ON_ERROR_STOP on
DO $$
BEGIN
 IF NOT EXISTS (
   SELECT 1 FROM pg_indexes WHERE schemaname='public' AND tablename='account'
    AND indexname='account_provider_identity_unique'
    AND indexdef='CREATE UNIQUE INDEX account_provider_identity_unique ON public.account USING btree (provider_id, account_id)'
 ) THEN RAISE EXCEPTION 'expected exact provider identity unique index missing'; END IF;
END $$;
-- Exercise the unique index. Temporary rows disappear at ROLLBACK.
BEGIN;
INSERT INTO public."user" (id, name, email, updated_at) VALUES
 ('baseline-test-u1','Test One','baseline-one@example.invalid',now()),
 ('baseline-test-u2','Test Two','baseline-two@example.invalid',now());
INSERT INTO public.account (id, account_id, provider_id, user_id, updated_at)
 VALUES ('baseline-test-a1','same-provider-id','google','baseline-test-u1',now());
DO $$
BEGIN
 BEGIN
   INSERT INTO public.account (id, account_id, provider_id, user_id, updated_at)
    VALUES ('baseline-test-a2','same-provider-id','google','baseline-test-u2',now());
   RAISE EXCEPTION 'duplicate provider identity was allowed';
 EXCEPTION WHEN unique_violation THEN
   NULL; -- Correct: unique index rejects second owner.
 END;
END $$;
ROLLBACK;
