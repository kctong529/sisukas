import json
from pathlib import Path
import unittest
ROOT = Path(__file__).resolve().parents[2]
class WorkflowIntegrationTest(unittest.TestCase):
    def test_commands_fail_closed(self):
        scripts = json.loads((ROOT/'package.json').read_text())['scripts']
        for name in ('db:generate','db:migrate','db:push'):
            self.assertIn('guard_db.cjs',scripts[name])
        guard=(ROOT/'scripts/migration_recovery/guard_db.cjs').read_text()
        self.assertIn("mode === 'push'",guard)
        self.assertIn('SISUKAS_DISPOSABLE_DB',guard)
        self.assertIn('localhost',guard)
        self.assertIn('migration_history.cjs',guard)
        self.assertIn('manifest.migrations.length !== 2', (ROOT/'scripts/migration_recovery/migration_history.cjs').read_text())
        self.assertIn("mode === 'studio'",guard)
    def test_canonical_config_is_separate(self):
        config=(ROOT/'drizzle.config.cjs').read_text()
        self.assertIn('drizzle/migrations',config)
        self.assertNotIn('dotenv.config',config)
    def test_snapshot_export_opt_in(self):
        script=(ROOT/'scripts/migration_recovery/test_disposable_drizzle_kit_generate.sh').read_text()
        self.assertIn('--export-snapshots',script)
        self.assertIn(".open('x')",script)
    def test_disposable_backend_harness(self):
        sh=(ROOT/'scripts/migration_recovery/test_disposable_backend_commands.sh').read_text()
        self.assertIn('network "container:$container"',sh)
        self.assertIn('npm run db:migrate',sh)
        self.assertIn('npm run db:generate',sh)
        self.assertIn('postgres:17',sh)
        self.assertIn('db:push',sh)
if __name__ == '__main__': unittest.main()
