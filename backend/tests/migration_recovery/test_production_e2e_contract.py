"""Offline safety contract for the opt-in disposable Production migrator rehearsal."""
from pathlib import Path
import json
import unittest

BACKEND = Path(__file__).resolve().parents[2]
SCRIPT = BACKEND / 'tests/migration_recovery/docker/test_production_migrator_e2e.sh'


class ProductionE2EContractTests(unittest.TestCase):
    def test_explicit_opt_in_and_no_ci_entry_point(self):
        scripts = json.loads((BACKEND / 'package.json').read_text())['scripts']
        self.assertEqual(
            scripts['db:test:prod-migrator:docker'],
            'bash tests/migration_recovery/docker/test_production_migrator_e2e.sh --disposable-only',
        )
        self.assertNotIn('db:test:prod-migrator:docker', scripts['db:check'])
        for workflow in (BACKEND.parent / '.github/workflows').glob('*.yml'):
            self.assertNotIn('db:test:prod-migrator:docker', workflow.read_text())

    def test_fixture_does_not_read_live_configuration_or_expose_ports(self):
        s = SCRIPT.read_text()
        self.assertIn("[[ \"${1:-}\" == '--disposable-only'", s)
        self.assertIn('docker network create --internal', s)
        self.assertIn('fixture-${ref}.invalid', s)
        self.assertIn('cp -R "$backend/scripts/db"', s)
        self.assertIn('cp -R "$backend/drizzle/migrations"', s)
        self.assertIn('"$tmp/backend/production.env"', s)
        self.assertIn('--read-only', s)
        self.assertIn('trap cleanup EXIT', s)
        self.assertNotIn('source "$backend/production.env"', s)
        self.assertNotIn('-p 5432:', s)
        self.assertNotIn('--network host', s)

    def test_actual_migrator_and_independent_postflight(self):
        s = SCRIPT.read_text()
        for required in ('remote-prod.cjs', 'run_cli plan', 'assert_refused verify',
                         'assert_refused apply', 'run_cli verify', 'psql_fixture',
                         '0001_provider_identity.sql', 'account_provider_identity_unique'):
            self.assertIn(required, s)
