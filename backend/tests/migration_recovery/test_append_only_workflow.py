"""#197 future migration history, beyond the two recovered baseline entries."""
import json
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

BACKEND = Path(__file__).resolve().parents[2]
CANONICAL = BACKEND / 'drizzle/migrations'
HISTORY = BACKEND / 'scripts/db/migration_history.cjs'
GUARD = BACKEND / 'scripts/db/guard_db.cjs'

class AppendOnlyWorkflow(unittest.TestCase):
    def run_history(self, directory):
        proc = subprocess.run(['node', '-e',
            'require(process.argv[1]).loadHistory(process.argv[2]);', str(HISTORY),str(directory)],
            capture_output=True,text=True)
        return proc

    def fixture(self, path):
        shutil.copytree(CANONICAL,path)
        return json.loads((path/'meta/_journal.json').read_text())

    def append(self, folder, journal, idx):
        tag=f'{idx:04}_sample_{idx}'
        stamp=1795000001000 + (idx-1)*1000
        (folder/f'{tag}.sql').write_text(f'SET search_path TO public;\n--> statement-breakpoint\nCREATE TABLE public.sisukas_{idx}(id text PRIMARY KEY);\n')
        journal['entries'].append({'idx':idx,'version':'7','when':stamp,'tag':tag,'breakpoints':True})
        (folder/'meta/_journal.json').write_text(json.dumps(journal))

    def test_baseline_accepts_two_additional_migrations(self):
        with tempfile.TemporaryDirectory() as d:
            folder=Path(d)/'migrations'; journal=self.fixture(folder)
            self.append(folder,journal,2)
            self.assertEqual(self.run_history(folder).returncode,0)
            self.append(folder,journal,3)
            self.assertEqual(self.run_history(folder).returncode,0)

    def test_baseline_tamper_and_invalid_append_are_rejected(self):
        with tempfile.TemporaryDirectory() as d:
            folder=Path(d)/'migrations'; journal=self.fixture(folder)
            self.append(folder,journal,2)
            (folder/'0000_sisukas_baseline.sql').write_text('SELECT 1;')
            self.assertNotEqual(self.run_history(folder).returncode,0)
        with tempfile.TemporaryDirectory() as d:
            folder=Path(d)/'migrations'; journal=self.fixture(folder)
            self.append(folder,journal,2)
            journal['entries'][2]['when']=1795000001000
            (folder/'meta/_journal.json').write_text(json.dumps(journal))
            self.assertNotEqual(self.run_history(folder).returncode,0)

    def test_append_missing_search_path_is_rejected(self):
        with tempfile.TemporaryDirectory() as d:
            folder=Path(d)/'migrations'; journal=self.fixture(folder)
            self.append(folder,journal,2)
            (folder/'0002_sample_2.sql').write_text('CREATE TABLE public.unprotected(id int);\n')
            result=self.run_history(folder)
            self.assertNotEqual(result.returncode,0)
            self.assertIn('search_path',result.stderr)

    def test_operator_readonly_plan_exact_hash_and_prefix(self):
        js = """
const {plan}=require(process.argv[1]);
const history=[{tag:'0000',when:10,sha256:'aa'},
  {tag:'0001',when:20,sha256:'bb'}, {tag:'0002',when:30,sha256:'cc'}];
const first=[{stamp:'10',hash:'aa'}, {stamp:'20',hash:'bb'}];
if(plan(history,first).map(x=>x.tag).join(',')!=='0002')process.exit(1);
for(const bad of [[{stamp:'10',hash:'bad'},{stamp:'20',hash:'bb'}],
                  [{stamp:'10',hash:'aa'}],
                  [...first,{stamp:'40',hash:'dd'}]]) {
  try {plan(history,bad); process.exit(2);} catch(e) {if(e.message.includes('exit')) throw e;}
}
"""
        result=subprocess.run(['node','-e',js,str(BACKEND/'scripts/db/remote-test.cjs')],capture_output=True,text=True)
        self.assertEqual(result.returncode,0,result.stderr)

    def test_operator_contract_not_prod_automation(self):
        scripts=json.loads((BACKEND/'package.json').read_text())['scripts']
        self.assertIn('remote-test.cjs plan',scripts['db:preflight:test'])
        self.assertNotIn('refuse-production', (BACKEND/'scripts/db/remote-test.cjs').read_text())
        self.assertIn('remote-test.cjs apply',scripts['db:migrate:test'])
        self.assertIn('remote-prod.cjs apply',scripts['db:migrate:prod'])
        source=(BACKEND/'scripts/db/remote-test.cjs').read_text()
        for term in ('SISUKAS_TEST_REVIEWED_SQL_SHA256','SISUKAS_TEST_BACKUP_SHA256',
                     'SISUKAS_TEST_MIGRATION_APPROVAL',
                     'pending.length !== 1'):
            self.assertIn(term,source)
        # Whitespace-only formatting must not break the TLS safety assertion.
        self.assertRegex(source, r'rejectUnauthorized\s*:\s*true')
        for p in (GUARD,HISTORY,BACKEND/'scripts/db/remote-test.cjs'):
            self.assertEqual(subprocess.run(['node','--check',str(p)],capture_output=True).returncode,0)

if __name__ == '__main__': unittest.main()
