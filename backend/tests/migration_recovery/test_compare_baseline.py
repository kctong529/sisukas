"""Offline regression tests for #197 schema comparison safeguard."""
import importlib.util
import unittest
from pathlib import Path

MODULE_PATH = Path(__file__).resolve().parents[2] / 'scripts/migration_recovery/compare_baseline.py'
spec = importlib.util.spec_from_file_location('compare_baseline', MODULE_PATH)
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)

HEADER = '-- PostgreSQL database dump\nCREATE TABLE public.account (id text);\n'
FOOTER = '\n-- PostgreSQL database dump complete\n'
IDX = ('\n--\n-- Name: account_provider_identity_unique; Type: INDEX; Schema: public; Owner: -\n'
       '--\n\nCREATE UNIQUE INDEX account_provider_identity_unique '
       'ON public.account USING btree (provider_id, account_id);\n\n')


class BaselineCompareTest(unittest.TestCase):
    def test_only_0006_is_allowed(self):
        prod = HEADER + '\n' + FOOTER
        test = HEADER + IDX + '\n' + FOOTER
        ok, _, candidate = module.compare(test, prod)
        self.assertTrue(ok)
        self.assertEqual(candidate, prod)

    def test_dump_restrict_markers_are_ignored(self):
        prod = HEADER + '\\restrict random123\n\n' + FOOTER
        test = HEADER + IDX + '\\restrict different321\n\n' + FOOTER
        self.assertTrue(module.compare(test, prod)[0])

    def test_unexpected_schema_change_fails(self):
        prod = HEADER + '\n' + FOOTER
        test = HEADER + IDX + 'ALTER TABLE public.account ADD COLUMN unexpected text;\n' + FOOTER
        ok, message, _ = module.compare(test, prod)
        self.assertFalse(ok)
        self.assertIn('Unexpected schema drift', message)

    def test_preexisting_prod_index_fails(self):
        prod = HEADER + IDX + FOOTER
        test = HEADER + IDX + FOOTER
        self.assertFalse(module.compare(test, prod)[0])

    def test_unexpected_index_definition_fails(self):
        prod = HEADER + '\n' + FOOTER
        test = HEADER + IDX.replace('provider_id, account_id', 'account_id') + FOOTER
        self.assertFalse(module.compare(test, prod)[0])


if __name__ == '__main__':
    unittest.main()
