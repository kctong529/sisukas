-- #197: deterministic fingerprint of *all* application rows, without displaying row contents.
-- Run only against a disposable restored database; output is a single MD5 digest.
CREATE OR REPLACE FUNCTION pg_temp.sisukas_public_digest() RETURNS text LANGUAGE plpgsql AS $$
DECLARE
    r record;
    table_hash text;
    accumulator text := '';
BEGIN
    FOR r IN
        SELECT c.relname AS table_name
        FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
        WHERE n.nspname = 'public' AND c.relkind IN ('r', 'p')
        ORDER BY c.relname
    LOOP
        EXECUTE format(
          'SELECT md5(coalesce(string_agg(to_jsonb(t)::text, E''\\n'' ORDER BY to_jsonb(t)::text), '''')) FROM public.%I t',
          r.table_name
        ) INTO table_hash;
        accumulator := accumulator || r.table_name || ':' || table_hash || E'\n';
    END LOOP;
    RETURN md5(accumulator);
END $$;
SELECT pg_temp.sisukas_public_digest();
