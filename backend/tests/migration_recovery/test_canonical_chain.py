"""Offline guardrails for proposed #197 canonical chain."""
import hashlib
import json
from datetime import datetime, timezone
from pathlib import Path
import unittest

BACKEND = Path(__file__).resolve().parents[2]
CANONICAL = BACKEND / 'drizzle/migrations'
RECOVERY = BACKEND / 'scripts/migration_recovery'

class CanonicalChainTest(unittest.TestCase):
    def test_journal_is_versioned_and_monotonic_not_future(self):
        manifest = json.loads((CANONICAL/'baseline-manifest.json').read_text())
        journal = json.loads((CANONICAL/'meta/_journal.json').read_text())
        self.assertEqual(journal['dialect'], 'postgresql')
        self.assertEqual(journal['version'], '7')
        self.assertGreaterEqual(len(journal['entries']), 2)
        timestamps = [entry['when'] for entry in journal['entries']]
        self.assertEqual(timestamps, sorted(set(timestamps)))
        self.assertGreater(timestamps[0], 1771736529154)
        self.assertLess(timestamps[-1], int(datetime.now(timezone.utc).timestamp()*1000))
        self.assertEqual([entry['tag'] for entry in journal['entries'][:2]],
                         [entry['tag'] for entry in manifest['migrations']])

    def test_all_migration_payloads_pinned(self):
        manifest = json.loads((CANONICAL/'baseline-manifest.json').read_text())
        for entry in manifest['migrations']:
            path = CANONICAL / (entry['tag']+'.sql')
            self.assertTrue(path.is_file())
            self.assertEqual(hashlib.sha256(path.read_bytes()).hexdigest(),entry['sha256'])
        self.assertEqual(manifest['baseline_reference_sha256'],
                         hashlib.sha256((RECOVERY/'reference/production_pre0006.sql').read_bytes()).hexdigest())
        self.assertEqual(manifest['original_0006_sha256'],
                         hashlib.sha256((BACKEND/'drizzle/sql/0006_account_provider_identity_unique.sql').read_bytes()).hexdigest())

    def test_baseline_formatting_preserves_executable_sql(self):
        baseline = (CANONICAL / '0000_sisukas_baseline.sql').read_text()
        original = (RECOVERY / 'reference/production_pre0006.sql').read_text()

        def executable_lines(source):
            return [line for line in source.splitlines()
                    if line.strip() and not line.lstrip().startswith('--')]

        # Fresh provisioning deliberately tolerates an already-created public schema.
        original = original.replace('CREATE SCHEMA public;',
                                    'CREATE SCHEMA IF NOT EXISTS public;')
        self.assertEqual(executable_lines(baseline), executable_lines(original))
        self.assertNotIn('--\n-- Name:', baseline)
        self.assertNotIn('--\n-- PostgreSQL database dump', baseline)

    def test_no_disposable_probe_or_missing_history_reconstruction(self):
        migration_files = sorted(p.name for p in CANONICAL.glob('*.sql'))
        self.assertEqual(migration_files[:2], ['0000_sisukas_baseline.sql','0001_provider_identity.sql'])
        self.assertNotIn('sisukas_197_migration_probe', '\n'.join((CANONICAL/p).read_text() for p in migration_files))
        self.assertNotIn('0001_illegal_the_fallen', (CANONICAL/'meta/_journal.json').read_text())

    def test_disposable_harness_is_isolated_and_preserves_data(self):
        shell=(Path(__file__).resolve().parent / 'docker' / 'test_disposable_canonical.sh').read_text()
        js=(RECOVERY/'verify_canonical.cjs').read_text()
        self.assertIn('docker run -d',shell)
        self.assertIn('unset DATABASE_URL',shell)
        self.assertNotIn('--publish',shell)
        self.assertNotIn('-p 5432',shell)
        self.assertIn('fingerprint capture',shell)
        self.assertIn('fingerprint verify',shell)
        self.assertIn('drizzle-orm/node-postgres/migrator',js)
        self.assertIn('await migrate(',js)
        self.assertIn('await checkJournal()',js)

if __name__ == '__main__':
    unittest.main()
