import json
import subprocess
import unittest
from pathlib import Path

BACKEND = Path(__file__).resolve().parents[2]
ROOT = BACKEND.parent
RECOVERY = BACKEND / 'scripts/migration_recovery'


class ContributorWorkflowTests(unittest.TestCase):
    def test_normal_commands_are_documented_and_safe(self):
        package = json.loads((BACKEND / 'package.json').read_text())
        scripts = package['scripts']
        self.assertIn('db:check', scripts)
        self.assertIn('db:test:docker', scripts)
        self.assertIn('guard_db.cjs migrate', scripts['db:migrate'])
        self.assertIn('guard_db.cjs push', scripts['db:push'])
        self.assertIn('documentation suite', (BACKEND / 'README.md').read_text())
        guide = (BACKEND / 'README.md').read_text()
        self.assertIn('Database migrations', guide)
        self.assertIn('Production', guide)

    def test_check_does_not_connect_to_database(self):
        script = (RECOVERY / 'check.sh').read_text()
        self.assertIn('unittest discover', script)
        self.assertIn('npm run db:generate', script)
        self.assertNotIn('psql ', script)
        self.assertNotIn('db:migrate', script)
        self.assertNotIn('pg_dump', script)

    def test_documentation_is_indexed(self):
        index = (RECOVERY / 'README.md').read_text()
        for path in [
            'docs/research/CANONICAL-CHAIN.md',
            'docs/operations/TEST-FIRST-ADOPTION-RUNBOOK.md',
            'docs/operations/RESTORE-REHEARSAL.md',
        ]:
            self.assertTrue((RECOVERY / path).exists(), path)
        self.assertIn('docs/operations/', index)
        self.assertIn('docs/research/', index)

    def test_shell_syntax(self):
        for path in [RECOVERY / 'check.sh', *sorted((BACKEND / 'tests/migration_recovery/docker').glob('test_disposable_*.sh'))]:
            result = subprocess.run(['bash','-n',str(path)], capture_output=True, text=True)
            self.assertEqual(result.returncode, 0, result.stderr)


if __name__ == '__main__':
    unittest.main()
