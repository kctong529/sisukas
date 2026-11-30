"""Offline safety checks for #197 Test rollback-only journal preview."""
import json
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[2]
FIXTURE = ROOT / 'scripts' / 'migration_recovery'
MIGRATIONS = ROOT / 'drizzle' / 'migrations'


class TestRollbackPreview(unittest.TestCase):
    def test_preview_has_no_commit_and_is_rollback_only(self):
        sql = (FIXTURE / 'preview_test_adoption_rollback.sql').read_text()
        statements = [line.strip().upper() for line in sql.splitlines()]
        self.assertNotIn('COMMIT;', statements)
        self.assertEqual(statements.count('ROLLBACK;'), 2)
        self.assertIn('BEGIN TRANSACTION READ ONLY;', statements)
        self.assertIn('pg_try_advisory_xact_lock', sql)
        self.assertIn('to_regclass(\'drizzle.__drizzle_migrations\') IS NOT NULL', sql)
        self.assertIn('Test rollback preview left no Drizzle journal', sql)

    def test_preview_markers_are_pinned_to_canonical_chain(self):
        sql = (FIXTURE / 'preview_test_adoption_rollback.sql').read_text()
        manifest = json.loads((MIGRATIONS / 'baseline-manifest.json').read_text())
        self.assertEqual(len(manifest['migrations']), 2)
        for entry in manifest['migrations']:
            self.assertIn(entry['sha256'], sql)
            self.assertIn(str(entry['when']), sql)
        self.assertNotIn('production_pre0006', sql)

    def test_live_identity_inputs_required(self):
        sql = (FIXTURE / 'preview_test_adoption_rollback.sql').read_text()
        for arg in ('rollback_preview_test', 'expected_database', 'expected_role', 'expected_server_address'):
            self.assertIn('\\if :{?' + arg + '}', sql)
        self.assertIn('YES_TEST_ROLLBACK_ONLY', sql)
        self.assertIn('Database identity mismatch', sql)

    def test_disposable_harness_no_remote_connection(self):
        shell = (Path(__file__).resolve().parent / 'docker' / 'test_disposable_test_rollback_preview.sh').read_text()
        self.assertIn('postgres:17', shell)
        self.assertIn('docker run', shell)
        self.assertNotIn('--publish', shell)
        self.assertNotIn('-p 5432', shell)
        self.assertNotIn('psql "$TEST_DATABASE_URL"', shell)
        self.assertIn('inspect_historical_state.sql', shell)
        self.assertIn('existing journal', shell)


if __name__ == '__main__':
    unittest.main()
