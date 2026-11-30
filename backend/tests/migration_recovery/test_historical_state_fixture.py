"""Static safety checks for the disposable #197 historical-state prototype."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[2] / 'scripts' / 'migration_recovery'


class HistoricalStateFixtureTest(unittest.TestCase):
    def test_preflight_is_read_only_and_fails_closed(self):
        sql = (ROOT / 'inspect_historical_state.sql').read_text()
        self.assertIn('BEGIN TRANSACTION READ ONLY;', sql)
        self.assertIn('ROLLBACK;', sql)
        self.assertIn('Unexpected Production journal history', sql)
        self.assertIn('Test historical state requires absent Drizzle journal', sql)
        self.assertIn('account_provider_identity_unique', sql)
        for forbidden in ('INSERT INTO drizzle.', 'UPDATE drizzle.', 'DELETE FROM drizzle.', 'CREATE TABLE drizzle.'):
            self.assertNotIn(forbidden, sql)

    def test_harness_has_no_external_db_connections(self):
        shell = (Path(__file__).resolve().parent / 'docker' / 'test_disposable_historical_states.sh').read_text()
        self.assertIn('docker run -d --name', shell)
        self.assertIn('trap cleanup EXIT', shell)
        self.assertIn('expect_rejection test_post0006', shell)
        self.assertIn('expect_rejection production_pre0006', shell)
        self.assertNotIn('DATABASE_URL', shell)
        self.assertNotIn('PGHOST', shell)
        self.assertNotIn('-p 5432:', shell)
        self.assertNotIn('--network host', shell)

    def test_journal_fixture_is_explicitly_disposable(self):
        fixture = (ROOT / 'disposable_production_journal.sql').read_text()
        self.assertIn('FIXTURE ONLY', fixture)
        self.assertIn('1769645984749', fixture)
        self.assertIn('b0a89b369ac699fb6f7f49e3c9c0ceab7b4123d94d12940d09d5495464a547ad', fixture)


if __name__ == '__main__':
    unittest.main()
