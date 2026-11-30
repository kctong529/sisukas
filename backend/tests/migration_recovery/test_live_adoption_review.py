"""#197 operator review gate offline regression tests."""
import importlib.util
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2] / 'scripts' / 'migration_recovery'
SPEC = importlib.util.spec_from_file_location('review_adoption_evidence', ROOT / 'review_adoption_evidence.py')
# Imports neighboring module plan_adoption (already installed in sibling tests via sys.path).
import sys
sys.path.insert(0, str(ROOT))
review = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(review)

TOC_TEST = ''';
; Format: CUSTOM
; Dumped from database version: 17.6
12; 2615 2200 SCHEMA - public owner
''' + ''.join(f'{i+40}; 0 0 TABLE DATA public {table} owner\n' for i, table in enumerate(sorted(review.EXPECTED_PUBLIC_TABLES)))
TOC_PROD = TOC_TEST + '''13; 2615 2201 SCHEMA - drizzle owner
55; 0 0 TABLE DATA drizzle __drizzle_migrations owner
'''


class ReviewGateTest(unittest.TestCase):
    def test_sql_readonly_and_no_journal_writes(self):
        sql = (ROOT / 'preflight_live_target.sql').read_text()
        self.assertIn('BEGIN TRANSACTION READ ONLY', sql)
        self.assertIn('\\ir inspect_historical_state.sql', sql)
        self.assertNotIn('INSERT INTO', sql.upper())
        self.assertNotIn('CREATE TABLE', sql.upper())

    def test_archives_must_be_private_and_fresh(self):
        with tempfile.TemporaryDirectory() as d:
            archive = Path(d) / 'test.dump'
            archive.write_bytes(b'fake fixture')
            archive.chmod(0o644)
            with self.assertRaisesRegex(ValueError, 'chmod 600'):
                review.inspect_archive(archive, 'test_post0006')
            archive.chmod(0o600)
            with patch.object(review.subprocess, 'run') as mocked:
                mocked.return_value.stdout = TOC_TEST
                with self.assertRaisesRegex(ValueError, 'stale'):
                    review.inspect_archive(archive, 'test_post0006', now=archive.stat().st_mtime + 90000)

    def test_expected_test_and_production_scope(self):
        with tempfile.TemporaryDirectory() as d:
            archive = Path(d) / 'backup.dump'
            archive.write_bytes(b'fixture')
            archive.chmod(0o600)
            with patch.object(review.subprocess, 'run') as mocked:
                mocked.return_value.stdout = TOC_TEST
                result = review.inspect_archive(archive, 'test_post0006')
                self.assertEqual(result['public_table_data_count'], 12)
                self.assertFalse(result['contains_historical_journal'])
                with self.assertRaisesRegex(ValueError, 'schema declarations'):
                    review.inspect_archive(archive, 'production_pre0006')
                mocked.return_value.stdout = TOC_PROD
                result = review.inspect_archive(archive, 'production_pre0006')
                self.assertTrue(result['contains_historical_journal'])
                with self.assertRaisesRegex(ValueError, 'schema declarations'):
                    review.inspect_archive(archive, 'test_post0006')

    def test_missing_table_data_fails_closed(self):
        with tempfile.TemporaryDirectory() as d:
            archive = Path(d) / 'backup.dump'
            archive.write_bytes(b'fixture')
            archive.chmod(0o600)
            with patch.object(review.subprocess, 'run') as mocked:
                mocked.return_value.stdout = TOC_TEST.replace('TABLE DATA public account ', 'TABLE DATA public absent ')
                with self.assertRaisesRegex(ValueError, 'public table-data'):
                    review.inspect_archive(archive, 'test_post0006')

    def test_runbook_requires_distinct_test_and_production_authorization(self):
        doc = (ROOT / 'docs/operations/TEST-FIRST-ADOPTION-RUNBOOK.md').read_text()
        self.assertIn('does not contain a command to modify shared', doc)
        self.assertIn('Connection is lost during COMMIT', doc)
        self.assertIn('#218', doc)


if __name__ == '__main__':
    unittest.main()
