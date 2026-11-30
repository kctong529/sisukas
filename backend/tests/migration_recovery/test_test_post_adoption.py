"""Offline constraints for the post-adoption Test verifier and disposable harness."""
from pathlib import Path
import json
import unittest

ROOT = Path(__file__).resolve().parents[2]
FIXTURE = ROOT / 'scripts' / 'migration_recovery'
MIGRATIONS = ROOT / 'drizzle' / 'migrations'


class TestPostAdoption(unittest.TestCase):
    def test_verifier_is_read_only(self):
        sql = (FIXTURE / 'verify_test_adoption.sql').read_text()
        self.assertIn('BEGIN TRANSACTION READ ONLY;', sql)
        self.assertIn('ROLLBACK;', sql)
        for statement in ('INSERT INTO', 'UPDATE drizzle.', 'DELETE FROM', 'CREATE TABLE', 'COMMIT;'):
            self.assertNotIn(statement, sql)

    def test_pinned_exactly_two_canonical_records(self):
        sql = (FIXTURE / 'verify_test_adoption.sql').read_text()
        manifest = json.loads((MIGRATIONS / 'baseline-manifest.json').read_text())
        self.assertEqual(len(manifest['migrations']), 2)
        for migration in manifest['migrations']:
            self.assertIn(migration['sha256'], sql)
            self.assertIn(str(migration['when']), sql)
        self.assertIn('migration_rows <> 2', sql)
        self.assertIn('policy_rows <> 41', sql)
        self.assertIn('rls_rows <> 11', sql)

    def test_disposable_harness_is_isolated_and_tests_corruption(self):
        sh = (Path(__file__).resolve().parent / 'docker' / 'test_disposable_test_post_adoption.sh').read_text()
        self.assertIn('postgres:17', sh)
        self.assertIn('docker run', sh)
        self.assertIn('unset DATABASE_URL', sh)
        self.assertNotIn('--publish', sh)
        self.assertNotIn('psql "$TEST_DATABASE_URL"', sh)
        self.assertIn('corrupted', sh)
        self.assertIn('public_data_digest.sql', sh)

    def test_runbook_requires_separate_live_approval(self):
        doc = (FIXTURE / 'docs/operations/TEST-POST-ADOPTION.md').read_text()
        self.assertIn('not** a substitute for', doc)
        self.assertIn('independently verify', doc)
        self.assertIn('read-only postflight', doc)
