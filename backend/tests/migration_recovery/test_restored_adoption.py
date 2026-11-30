"""Static fail-closed regression checks for the disposable restored-adoption rehearsal."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[2] / 'scripts' / 'migration_recovery'


class RestoredAdoptionTest(unittest.TestCase):
    def test_isolated_archive_only(self):
        sh = (ROOT / 'rehearse_restored_adoption.sh').read_text()
        self.assertIn('docker run -d', sh)
        self.assertIn('docker cp "$dump"', sh)
        self.assertIn('unset DATABASE_URL', sh)
        self.assertIn('trap cleanup EXIT', sh)
        self.assertNotIn('--publish', sh)
        self.assertNotIn('-p 5432:', sh)
        self.assertNotIn('psql "$PRODUCTION_DATABASE_URL"', sh)

    def test_production_does_not_run_migrator(self):
        sh = (ROOT / 'rehearse_restored_adoption.sh').read_text()
        self.assertIn('if [[ "$state" == test_post0006 ]]; then', sh)
        self.assertIn('node verify_canonical.cjs test /migrations', sh)
        self.assertIn('Production 0001 remains pending', sh)
        self.assertNotIn('node verify_canonical.cjs production', sh)

    def test_transactional_adoption_preflight(self):
        sql = (ROOT / 'adopt_restored_state.sql').read_text()
        self.assertTrue(sql.startswith('-- #197 DISPOSABLE ONLY'))
        self.assertIn('BEGIN;', sql)
        self.assertIn('COMMIT;', sql)
        self.assertIn('Unexpected Production historical journal', sql)
        self.assertIn("WHERE current_setting('recovery.expected_state')='test_post0006'", sql)
        self.assertIn('1795000000000', sql)
        self.assertIn('1795000001000', sql)
        self.assertNotIn('DROP TABLE', sql.upper())

    def test_all_public_data_fingerprinted(self):
        digest = (ROOT / 'public_data_digest.sql').read_text()
        self.assertIn("n.nspname = 'public'", digest)
        self.assertIn('to_jsonb(t)::text', digest)
        self.assertIn('ORDER BY c.relname', digest)

    def test_synthetic_scenarios_and_rehearsal_documented(self):
        sh = (Path(__file__).resolve().parent / 'docker' / 'test_disposable_restored_adoption.sh').read_text()
        doc = (ROOT / 'docs/operations/RESTORED-ADOPTION.md').read_text()
        for state in ('production_pre0006', 'test_post0006'):
            self.assertIn(state, sh)
            self.assertIn(state, doc)
        self.assertIn('not full supabase', doc.lower().replace('**', ''))

if __name__ == '__main__':
    unittest.main()
