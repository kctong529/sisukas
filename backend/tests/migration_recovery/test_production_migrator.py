"""Fail-closed Production journal and operator controls; no remote connections."""
import json
from pathlib import Path
import subprocess
import shutil
import unittest
import tempfile

ROOT = Path(__file__).resolve().parents[2]

class ProductionMigratorTests(unittest.TestCase):
    def test_scripts_are_explicit_and_not_in_ci(self):
        scripts = json.loads((ROOT/'package.json').read_text())['scripts']
        for key, mode in [('db:preflight:prod','plan'),
                          ('db:migrate:prod','apply'), ('db:verify:prod','verify')]:
            self.assertEqual(scripts[key], f'node scripts/db/remote-prod.cjs {mode}')
        self.assertNotIn('db:migrate:prod:dry-run', scripts)
        self.assertNotIn('db:migrate:test:dry-run', scripts)
        cli=(ROOT/'scripts/db/remote-prod.cjs').read_text()
        for token in ('PROD_DATABASE_URL','SISUKAS_EXPECTED_PROD_PROJECT_REF',
                      'SISUKAS_EXPECTED_PROD_HOST','SISUKAS_EXPECTED_PROD_SERVER',
                      'SISUKAS_PROD_REVIEWED_SQL_SHA256','SISUKAS_PROD_BACKUP_SHA256',
                      'SISUKAS_PROD_MIGRATION_APPROVAL','rejectUnauthorized: true',
                      'pending.length !== 1','await migrate('):
            self.assertIn(token,cli)
        for script in ('remote-prod.cjs','production_history.cjs'):
            self.assertEqual(subprocess.run(['node','--check',str(ROOT/'scripts/db'/script)]).returncode,0)

    def test_legacy_marker_is_required_and_pending_is_exact(self):
        js=r"""
const {planProduction, LEGACY} = require(process.argv[1]);
const history=[{tag:'0000',when:10,sha256:'aa'},{tag:'0001',when:20,sha256:'bb'}];
const prefix=[{id:1,...LEGACY},{id:2,stamp:'10',hash:'aa'}];
if(planProduction(history,prefix).map(x=>x.tag).join()!=='0001')process.exit(1);
if(planProduction(history,[...prefix,{id:3,stamp:'20',hash:'bb'}]).length!==0)process.exit(2);
for(const rows of [prefix.slice(0,1),[{id:1,stamp:LEGACY.stamp,hash:'bad'},prefix[1]],
 [{...prefix[0],id:9},prefix[1]],[prefix[0],{...prefix[1],hash:'bad'}],
 [...prefix,{id:3,stamp:'30',hash:'cc'}]]) {
 try {planProduction(history,rows);process.exit(3);} catch(e) {if(e.message.includes('exit'))throw e;}
}
"""
        result = subprocess.run(['node','-e',js,str(ROOT/'scripts/db/production_history.cjs')],capture_output=True,text=True)
        self.assertEqual(result.returncode,0,result.stderr)

    def test_without_credentials_every_mode_refuses(self):
        with tempfile.TemporaryDirectory() as directory:
            preload = Path(directory) / "hide-config.cjs"
            preload.write_text("""
    const fs = require('node:fs');
    const original = fs.readFileSync;
    fs.readFileSync = function(file, ...args) {
    if (String(file).endsWith('/production.env')) {
        throw new Error('REFUSED: Production configuration unavailable');
    }
    return original.call(this, file, ...args);
    };
    """)

            for mode in ("plan", "verify", "apply"):
                cmd = [
                    "node", "--require", str(preload),
                    str(ROOT / "scripts/db/remote-prod.cjs"),
                    mode,
                ]
                if mode == "apply":
                    cmd.append("0001_provider_identity")

                result = subprocess.run(
                    cmd,
                    env={"PATH": str(Path(shutil.which("node")).parent)},
                    capture_output=True,
                    text=True,
                )

                self.assertNotEqual(result.returncode, 0)
                self.assertIn("REFUSED", result.stderr)
