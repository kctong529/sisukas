"""Offline guardrail tests for the disposable provisioning harness."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[2]
FIXTURE = ROOT / 'scripts' / 'migration_recovery'


class DisposableFixtureTest(unittest.TestCase):
    def test_not_using_shared_database_env(self):
        script = (Path(__file__).resolve().parent / 'docker' / 'test_disposable_baseline.sh').read_text()
        self.assertIn('docker run --rm', script)
        self.assertIn('docker exec -i', script)
        self.assertIn('trap cleanup EXIT', script)
        self.assertNotIn('DATABASE_URL', script)
        self.assertNotIn('--publish', script)

    def test_guardrails_and_verification(self):
        before = (FIXTURE / 'disposable_verify_pre0006.sql').read_text()
        after = (FIXTURE / 'disposable_verify_post0006.sql').read_text()
        self.assertIn('expected 12 public tables', before)
        self.assertIn('expected 41 RLS policies', before)
        self.assertIn('expected RLS on 11 tables', before)
        self.assertIn('unique_violation', after)
        self.assertIn('ROLLBACK;', after)


if __name__ == '__main__':
    unittest.main()
