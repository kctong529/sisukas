"""Static fail-closed checks for #238 Production adoption operations."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[2] / 'scripts' / 'migration_recovery'


class ProductionBaselineTests(unittest.TestCase):
    def test_reviewed_operation_is_baseline_only(self):
        sql = (ROOT / 'commit_production_baseline.sql').read_text()
        self.assertIn('COMMIT_SISUKAS_238_PRODUCTION_BASELINE_ONLY', sql)
        self.assertIn('pg_try_advisory_xact_lock', sql)
        self.assertIn('LOCK TABLE drizzle.__drizzle_migrations', sql)
        self.assertIn('1769645984749', sql)
        self.assertIn('b0a89b369ac699fb6f7f49e3c9c0ceab7b4123d94d12940d09d5495464a547ad', sql)
        self.assertIn('bd37dd5f08278ed6f0b09f5af2b762aac7a297b8b709179ff8820147e393b37b', sql)
        self.assertIn('COMMIT;', sql)
        self.assertEqual(sql.count('INSERT INTO drizzle.__drizzle_migrations'), 1)
        self.assertNotIn('CREATE UNIQUE INDEX account_provider_identity_unique', sql)

    def test_separate_read_only_postflight(self):
        sql = (ROOT / 'verify_production_baseline.sql').read_text()
        self.assertIn('BEGIN TRANSACTION READ ONLY;', sql)
        self.assertIn('ROLLBACK;', sql)
        self.assertNotIn('COMMIT;', sql)
        self.assertNotIn('INSERT INTO ', sql)
        self.assertNotIn('UPDATE drizzle.', sql)

    def test_docker_harness_cannot_take_remote_url(self):
        src = (ROOT.parents[1] / 'tests' / 'migration_recovery' / 'docker' /
               'test_disposable_production_baseline.sh').read_text()
        self.assertIn('[[ $# -eq 2', src)
        self.assertIn('"$dump" == /*', src)
        self.assertIn('pg_restore --exit-on-error', src)
        self.assertIn('commit_production_baseline.sql', src)
        self.assertIn('audit_supabase_security.sql', src)
        self.assertIn('historical_before', src)
        self.assertIn('docker run -d', src)
        self.assertNotIn('--publish', src)
        self.assertNotIn('-p 5432:5432', src)
        self.assertIn('unset DATABASE_URL', src)


if __name__ == '__main__':
    unittest.main()
