"""Static fail-closed checks for #197 Test-only journal commit candidate."""
from pathlib import Path
import json
import unittest

ROOT = Path(__file__).resolve().parents[2]
FIXTURE = ROOT / 'scripts/migration_recovery'
MANIFEST = ROOT / 'drizzle/migrations/baseline-manifest.json'


class TestCommitAdoption(unittest.TestCase):
    def test_explicit_commit_and_read_only_postflight(self):
        sql = (FIXTURE / 'commit_test_adoption.sql').read_text()
        self.assertIn('COMMIT;', sql)
        self.assertIn('\\ir verify_test_adoption.sql', sql)
        self.assertIn('pg_try_advisory_xact_lock(197, 10)', sql)
        self.assertIn('to_regclass(\'drizzle.__drizzle_migrations\') IS NOT NULL', sql)
        self.assertIn('CREATE SCHEMA drizzle;', sql)
        self.assertIn('CREATE TABLE drizzle.__drizzle_migrations', sql)
        self.assertNotIn('production_pre0006', sql.lower())

    def test_pinned_markers(self):
        sql = (FIXTURE / 'commit_test_adoption.sql').read_text()
        data = json.loads(MANIFEST.read_text())
        for item in data['migrations']:
            self.assertIn(item['sha256'], sql)
            self.assertIn(str(item['when']), sql)
        self.assertIn('COMMIT_SISUKAS_197_TEST_ONLY', sql)

    def test_harness_is_disposable(self):
        script = (Path(__file__).resolve().parent / 'docker' / 'test_disposable_test_commit.sh').read_text()
        self.assertIn('postgres:17', script)
        self.assertIn('docker run', script)
        self.assertIn('unset DATABASE_URL', script)
        self.assertNotIn('TEST_DATABASE_URL"', script)
        self.assertIn('wrong database identity accepted', script)
        self.assertIn('repeated adoption accepted', script)
        self.assertIn('public_data_digest.sql', script)

    def test_documented_live_guard(self):
        text = (FIXTURE / 'docs/operations/TEST-COMMIT-ADOPTION.md').read_text()
        self.assertIn('not a substitute for', text)
        self.assertIn('full', text)
        self.assertIn('PITR', text)
        self.assertIn('ambiguous', text)
        self.assertIn('#218', text)


if __name__ == '__main__':
    unittest.main()
