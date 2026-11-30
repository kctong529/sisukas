"""Static fail-closed guardrails for scoped restore rehearsal."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[2] / 'scripts/migration_recovery'

class RestoreRehearsalTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.script = (ROOT / 'rehearse_local_restore.sh').read_text()
        cls.docs = (ROOT / 'docs/operations/RESTORE-REHEARSAL.md').read_text()

    def test_isolation(self):
        for token in ('postgres:17', 'docker cp "$dump"',
                      'unset DATABASE_URL DIRECT_URL', 'trap cleanup EXIT',
                      'pg_restore --exit-on-error', '--no-owner --no-acl'):
            self.assertIn(token, self.script)
        for forbidden in ('--publish', '-p 5432', 'drizzle-kit push',
                          'INSERT INTO drizzle.__drizzle_migrations'):
            self.assertNotIn(forbidden, self.script)

    def test_requires_explicit_state_and_archive(self):
        self.assertIn('production_pre0006', self.script)
        self.assertIn('test_post0006', self.script)
        self.assertIn('pg_restore --list', self.script)
        self.assertIn('inspect_historical_state.sql', self.script)
        self.assertIn('BEGIN READ ONLY;', self.script)

    def test_synthetic_restore_harness(self):
        shell = (Path(__file__).resolve().parent / 'docker' / 'test_disposable_restore_rehearsal.sh').read_text()
        self.assertIn('pg_dump -U postgres -d postgres -Fc', shell)
        self.assertIn('rehearse_local_restore.sh', shell)
        self.assertIn('postgres:17', shell)
        self.assertNotIn('--publish', shell)

    def test_documented_scope_not_full_backup(self):
        self.assertIn('NOT full disaster-recovery backups', self.docs)
        self.assertIn('separate full disaster-recovery backup', self.docs)
        self.assertIn('--schema=public --schema=drizzle', self.docs)
        self.assertIn('does not create adoption markers', self.docs.lower())

if __name__ == '__main__':
    unittest.main()
