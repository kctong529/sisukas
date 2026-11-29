-- #197 DISPOSABLE ONLY. Never apply this SQL to Test, Production, or a database
-- reachable through a host port/tunnel. The shell harness controls all inputs.
-- Parameters: expected_state, baseline_hash, provider_hash.
BEGIN;
SELECT pg_catalog.set_config('recovery.expected_state', :'expected_state', true);
SELECT pg_catalog.set_config('recovery.baseline_hash', :'baseline_hash', true);
SELECT pg_catalog.set_config('recovery.provider_hash', :'provider_hash', true);
DO $$
DECLARE
    state text := current_setting('recovery.expected_state');
    n int;
    has_index boolean;
BEGIN
    IF state NOT IN ('production_pre0006', 'test_post0006') THEN
        RAISE EXCEPTION 'Unsupported restored state';
    END IF;
    SELECT count(*) INTO n FROM information_schema.tables
      WHERE table_schema='public' AND table_type='BASE TABLE';
    IF n <> 12 THEN RAISE EXCEPTION 'Unexpected application table count: %', n; END IF;
    SELECT EXISTS (SELECT 1 FROM pg_indexes WHERE schemaname='public'
      AND indexname='account_provider_identity_unique') INTO has_index;
    IF has_index <> (state='test_post0006') THEN
        RAISE EXCEPTION 'Provider index inconsistent with historical state';
    END IF;
    IF state='production_pre0006' THEN
        IF to_regclass('drizzle.__drizzle_migrations') IS NULL THEN
            RAISE EXCEPTION 'Production historical journal missing';
        END IF;
        SELECT count(*) INTO n FROM drizzle.__drizzle_migrations;
        IF n <> 1 OR NOT EXISTS (
            SELECT 1 FROM drizzle.__drizzle_migrations
            WHERE created_at=1769645984749 AND length(hash)>0
        ) THEN RAISE EXCEPTION 'Unexpected Production historical journal'; END IF;
    ELSE
        IF to_regclass('drizzle.__drizzle_migrations') IS NOT NULL THEN
            RAISE EXCEPTION 'Test journal was expected to be absent';
        END IF;
    END IF;
END $$;
CREATE SCHEMA IF NOT EXISTS drizzle;
CREATE TABLE IF NOT EXISTS drizzle.__drizzle_migrations (
    id serial PRIMARY KEY, hash text NOT NULL, created_at bigint
);
INSERT INTO drizzle.__drizzle_migrations(hash,created_at)
VALUES (current_setting('recovery.baseline_hash'), 1795000000000);
INSERT INTO drizzle.__drizzle_migrations(hash,created_at)
SELECT current_setting('recovery.provider_hash'), 1795000001000
WHERE current_setting('recovery.expected_state')='test_post0006';
DO $$
DECLARE
    state text := current_setting('recovery.expected_state');
    n int;
BEGIN
    SELECT count(*) INTO n FROM drizzle.__drizzle_migrations;
    IF n <> 2 THEN
        RAISE EXCEPTION 'Unexpected adopted journal length: %', n;
    END IF;
    IF (SELECT count(*) FROM drizzle.__drizzle_migrations WHERE created_at=1795000000000
      AND hash=current_setting('recovery.baseline_hash')) <> 1 THEN
        RAISE EXCEPTION 'Canonical baseline marker missing';
    END IF;
    IF (
        SELECT count(*)
        FROM drizzle.__drizzle_migrations
        WHERE created_at = 1795000001000
        AND hash = current_setting('recovery.provider_hash')
    ) <> (CASE WHEN state = 'test_post0006' THEN 1 ELSE 0 END) THEN
        RAISE EXCEPTION 'Provider-identity boundary violated';
    END IF;
END $$;
COMMIT;
