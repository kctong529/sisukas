-- #197: Read-only security inventory for Supabase Test/Production.
-- Run via psql -X -v ON_ERROR_STOP=1 -f ... with an appropriately privileged
-- read-only connection. No application rows, tokens or passwords are selected.
-- Compare the two exports; never use this report to authorize migration writes.
BEGIN READ ONLY;

SELECT 'role' AS kind, r.rolname AS object, '' AS detail,
       format('can_login=%s;superuser=%s;bypass_rls=%s;inherit=%s',
              r.rolcanlogin,r.rolsuper,r.rolbypassrls,r.rolinherit) AS definition
FROM pg_catalog.pg_roles r
WHERE r.rolname IN ('anon','authenticated','service_role','postgres','authenticator')
UNION ALL
SELECT 'table_rls', c.oid::regclass::text, '',
       format('enabled=%s;forced=%s;owner=%s',c.relrowsecurity,c.relforcerowsecurity,pg_get_userbyid(c.relowner))
FROM pg_catalog.pg_class c JOIN pg_catalog.pg_namespace n ON n.oid=c.relnamespace
WHERE n.nspname='public' AND c.relkind IN ('r','p')
UNION ALL
SELECT 'policy', p.schemaname||'.'||p.tablename, p.policyname,
       format('permissive=%s;roles=%s;command=%s;using=%s;check=%s',
              p.permissive,array_to_string(p.roles,','),p.cmd,coalesce(p.qual,'<null>'),coalesce(p.with_check,'<null>'))
FROM pg_catalog.pg_policies p WHERE p.schemaname='public'
UNION ALL
SELECT 'schema_privilege', 'public', r.rolname,
       format('USAGE=%s;CREATE=%s',
              has_schema_privilege(r.oid,'public','USAGE'),
              has_schema_privilege(r.oid,'public','CREATE'))
FROM pg_catalog.pg_roles r WHERE r.rolname IN ('anon','authenticated','service_role')
UNION ALL
SELECT 'table_privilege', c.oid::regclass::text, r.rolname,
       format('SELECT=%s;INSERT=%s;UPDATE=%s;DELETE=%s;TRUNCATE=%s;REFERENCES=%s;TRIGGER=%s',
              has_table_privilege(r.oid,c.oid,'SELECT'),
              has_table_privilege(r.oid,c.oid,'INSERT'),
              has_table_privilege(r.oid,c.oid,'UPDATE'),
              has_table_privilege(r.oid,c.oid,'DELETE'),
              has_table_privilege(r.oid,c.oid,'TRUNCATE'),
              has_table_privilege(r.oid,c.oid,'REFERENCES'),
              has_table_privilege(r.oid,c.oid,'TRIGGER'))
FROM pg_catalog.pg_class c
JOIN pg_catalog.pg_namespace n ON n.oid=c.relnamespace
CROSS JOIN pg_catalog.pg_roles r
WHERE n.nspname='public' AND c.relkind IN ('r','p')
AND r.rolname IN ('anon','authenticated','service_role')
ORDER BY 1,2,3,4;

ROLLBACK;
