-- #197: Read-only database/migration inventory. Run separately on Test and Production.
-- Use a read-only connection and independently verify the destination before running.
\set ON_ERROR_STOP on
\pset pager off
BEGIN TRANSACTION READ ONLY;
SET LOCAL statement_timeout = '15s';
SET LOCAL lock_timeout = '3s';

\echo '== Database identity (do not include passwords in shared output) =='
SELECT current_database() AS database_name,
       current_user AS connected_role,
       inet_server_addr() AS server_address,
       inet_server_port() AS server_port,
       current_setting('server_version') AS postgresql_version,
       current_setting('transaction_read_only') AS read_only;

\echo '== Public application tables and RLS =='
SELECT
    n.nspname AS schemaname,
    c.relname AS tablename,
    pg_get_userbyid(c.relowner) AS tableowner,
    c.relrowsecurity AS rowsecurity,
    c.relforcerowsecurity AS forcerowsecurity
FROM pg_catalog.pg_class AS c
JOIN pg_catalog.pg_namespace AS n
    ON n.oid = c.relnamespace
WHERE n.nspname = 'public'
  AND c.relkind IN ('r', 'p')
ORDER BY c.relname;

\echo '== Drizzle journal existence =='
SELECT to_regclass('drizzle.__drizzle_migrations') IS NOT NULL AS journal_exists;

\echo '== Drizzle journal columns =='
SELECT
    table_schema,
    table_name,
    column_name,
    data_type,
    is_nullable
FROM information_schema.columns
WHERE table_schema = 'drizzle'
  AND table_name = '__drizzle_migrations'
ORDER BY ordinal_position;

-- Execute the read-only SELECT only if the journal exists.
SELECT 'SELECT id, hash, created_at, '
    || 'to_timestamp(created_at / 1000.0) AS migration_timestamp '
    || 'FROM drizzle.__drizzle_migrations ORDER BY id;'
WHERE to_regclass('drizzle.__drizzle_migrations') IS NOT NULL
\gexec

\echo '== Relevant objects installed =='
SELECT 'public.course_snapshots' AS object, to_regclass('public.course_snapshots') IS NOT NULL AS exists
UNION ALL SELECT 'public.calendar_hidden_groups', to_regclass('public.calendar_hidden_groups') IS NOT NULL
UNION ALL SELECT 'public.calendar_occurrence_overrides', to_regclass('public.calendar_occurrence_overrides') IS NOT NULL
UNION ALL SELECT 'public.account', to_regclass('public.account') IS NOT NULL;

\echo '== Index definitions relevant to migrations 0004 and 0006 =='
SELECT schemaname, tablename, indexname, indexdef
FROM pg_indexes
WHERE schemaname='public'
  AND indexname IN ('plans_one_active_per_user','account_provider_identity_unique')
ORDER BY indexname;

\echo '== Trigger definitions on plans =='
SELECT t.tgname, pg_get_triggerdef(t.oid) AS definition
FROM pg_trigger t
JOIN pg_class c ON c.oid=t.tgrelid
JOIN pg_namespace n ON n.oid=c.relnamespace
WHERE n.nspname='public' AND c.relname='plans' AND NOT t.tgisinternal
ORDER BY t.tgname;

\echo '== RLS policies (names and command only) =='
SELECT schemaname, tablename, policyname, permissive, roles, cmd
FROM pg_policies WHERE schemaname='public'
ORDER BY tablename, policyname;

\echo '== Custom migration SQL checksum is computed offline, not from the database =='
ROLLBACK;
