"""Guardrails for #197 Supabase security verification (no live writes)."""
from pathlib import Path
import unittest

BACKEND = Path(__file__).resolve().parents[2]
FIXTURE = BACKEND / 'scripts/migration_recovery'

class SupabaseSecurityTest(unittest.TestCase):
    def test_inventory_is_read_only_and_covers_acl_and_policy(self):
        sql = (FIXTURE/'audit_supabase_security.sql').read_text()
        self.assertIn('BEGIN READ ONLY;', sql)
        self.assertIn('ROLLBACK;', sql)
        for token in ('pg_policies', 'has_table_privilege', 'has_schema_privilege',
                      'rolbypassrls', 'relrowsecurity', 'ORDER BY 1,2,3,4'):
            self.assertIn(token, sql)
        self.assertNotIn('public."user"', sql)  # No actual user rows queried.

    def test_rls_behavior_is_explicitly_disposable_and_rolled_back(self):
        sql = (FIXTURE/'disposable_rls_behavior.sql').read_text()
        self.assertIn('BEGIN;', sql)
        self.assertIn('SET LOCAL ROLE authenticated;', sql)
        self.assertIn('RESET ROLE;', sql)
        self.assertIn('ROLLBACK;', sql)
        self.assertIn('insufficient_privilege', sql)
        self.assertIn('request.jwt.claim.sub', sql)
        self.assertIn('verification deny-all', sql)

    def test_harness_has_no_external_db_urls_or_ports(self):
        sh = (Path(__file__).resolve().parent / 'docker' / 'test_disposable_supabase_security.sh').read_text()
        self.assertIn('postgres:17', sh)
        self.assertIn('unset DATABASE_URL DIRECT_URL', sh)
        self.assertIn('docker exec -i "$container" psql', sh)
        self.assertNotIn('--publish', sh)
        self.assertNotIn('-p 5432', sh)
        self.assertIn('audit_supabase_security.sql', sh)

if __name__ == '__main__':
    unittest.main()
