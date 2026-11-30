"""Offline regression tests for the pinned #197 adoption-plan guardrails."""
from pathlib import Path
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2] / 'scripts' / 'migration_recovery'
sys.path.insert(0, str(ROOT))
from plan_adoption import build_plan, classify, REFERENCE, EXPECTED_BASELINE_SHA256, sha256


class AdoptionPlanTest(unittest.TestCase):
    def test_reference_hash_is_pinned(self):
        self.assertEqual(sha256(REFERENCE), EXPECTED_BASELINE_SHA256)

    def test_classifies_known_historical_journals(self):
        test = '== Drizzle journal existence ==\n journal_exists\n-----\n f\n(1 row)\n== Drizzle journal columns ==\n(0 rows)\n== Relevant objects installed =='
        prod = ('== Drizzle journal existence ==\n journal_exists\n----\n t\n(1 row)\n'
                'id | hash | created_at\n1 | b0a89b369ac699fb6f7f49e3c9c0ceab7b4123d94d12940d09d5495464a547ad | 1769645984749\n(1 row)\n'
                '== Relevant objects installed ==')
        self.assertEqual(classify(test, 'test'), 'journal_absent')
        self.assertEqual(classify(prod, 'production'), 'historical_0000_only')
        with self.assertRaises(ValueError):
            classify(prod, 'test')
        with self.assertRaises(ValueError):
            classify(test, 'production')

    def test_rejects_bad_journal(self):
        bad = ('== Drizzle journal existence ==\n journal_exists\n----\n t\n(1 row)\n'
               'id | hash | created_at\n1 | changed | 1769645984749\n(1 row)\n'
               '== Relevant objects installed ==')
        with self.assertRaises(ValueError):
            classify(bad, 'production')

    def test_refuses_unrelated_or_incomplete_inventory(self):
        with self.assertRaises(ValueError):
            classify('some other report', 'production')


if __name__ == '__main__':
    unittest.main()
