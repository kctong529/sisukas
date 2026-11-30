-- #197: TEST FIXTURE ONLY. Executed inside a disposable postgres:17 container.
-- This is NOT a Supabase bootstrap and MUST NOT be applied to a shared database.
-- The default PostgreSQL template includes public; the candidate dump creates it.
DROP SCHEMA IF EXISTS public CASCADE;
CREATE ROLE authenticated NOLOGIN;
CREATE SCHEMA auth;
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$
  SELECT NULLIF(current_setting('request.jwt.claim.sub', true), '')::uuid
$$;
