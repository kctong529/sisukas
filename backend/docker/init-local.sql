-- Only runs on first initialization of the isolated postgres-dev volume.
-- Minimal Supabase compatibility needed by canonical baseline policies.
CREATE ROLE authenticated NOLOGIN;
CREATE SCHEMA auth;
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$
  SELECT NULLIF(current_setting('request.jwt.claim.sub', true), '')::uuid
$$;
