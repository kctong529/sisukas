"""Offline safety checks for #197 Drizzle Kit snapshot probe."""
from pathlib import Path
import unittest
import tempfile
import json
BACKEND=Path(__file__).resolve().parents[2]
RECOVERY=BACKEND/'scripts/migration_recovery'
class SnapshotGenerationTest(unittest.TestCase):
    def test_is_disposable_and_does_not_use_database(self):
        shell=(Path(__file__).resolve().parent / 'docker' / 'test_disposable_drizzle_kit_generate.sh').read_text()
        self.assertIn('unset DATABASE_URL',shell)
        self.assertIn('mktemp -d',shell)
        self.assertIn('node:22-bookworm',shell)
        self.assertNotIn('db:migrate',shell)
        self.assertNotIn('drizzle-kit push',shell)
    def test_generates_noop_and_additive_probe(self):
        shell=(Path(__file__).resolve().parent / 'docker' / 'test_disposable_drizzle_kit_generate.sh').read_text()
        self.assertIn('drizzle-kit generate',shell)
        self.assertIn('sisukas_197_generation_probe',shell)
        self.assertIn('Unexpected destructive or unrelated',shell)
        self.assertIn('Unexpected additional migration',shell)
    def test_snapshot_builder_rejects_bad_version(self):
        import importlib.util
        spec=importlib.util.spec_from_file_location('prepare_snapshot_probe',RECOVERY/'prepare_snapshot_probe.py')
        module=importlib.util.module_from_spec(spec);spec.loader.exec_module(module)
        with tempfile.TemporaryDirectory() as d:
            p=Path(d); snapshot=p/'generated.json'; output=p/'staged'
            snapshot.write_text(json.dumps({'version':'9','dialect':'postgresql'}))
            with self.assertRaises(ValueError):
                module.prepare(snapshot,BACKEND/'drizzle/migrations',output)
            self.assertFalse(output.exists())
    def test_snapshot_builder_removes_only_expected_index(self):
        import importlib.util
        spec=importlib.util.spec_from_file_location('prepare_snapshot_probe',RECOVERY/'prepare_snapshot_probe.py')
        module=importlib.util.module_from_spec(spec);spec.loader.exec_module(module)
        with tempfile.TemporaryDirectory() as d:
            p=Path(d); snapshot=p/'generated.json'; output=p/'staged'
            tables={f'public.t{i}':{'name':f't{i}', 'schema':'public', 'indexes':{}} for i in range(11)}
            tables['public.account']={'name':'account','schema':'public','indexes':{
                'account_provider_identity_unique':{
                    'name':'account_provider_identity_unique','isUnique':True,
                    'columns':[{'expression':'provider_id'},{'expression':'account_id'}]
                }, 'account_userId_idx':{'name':'account_userId_idx'}
            }}
            snapshot.write_text(json.dumps({'version':'7','dialect':'postgresql',
                'id':'source','prevId':'source-prev','tables':tables}))
            module.prepare(snapshot,BACKEND/'drizzle/migrations',output)
            before=json.loads((output/'meta/0000_snapshot.json').read_text())
            after=json.loads((output/'meta/0001_snapshot.json').read_text())
            self.assertNotIn('account_provider_identity_unique', before['tables']['public.account']['indexes'])
            self.assertIn('account_provider_identity_unique',after['tables']['public.account']['indexes'])
            self.assertEqual(after['prevId'],before['id'])
            self.assertEqual(before['tables']['public.account']['indexes']['account_userId_idx'],
                             after['tables']['public.account']['indexes']['account_userId_idx'])
if __name__=='__main__': unittest.main()
