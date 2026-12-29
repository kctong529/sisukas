from pathlib import Path
import json
import unittest
ROOT = Path(__file__).resolve().parents[3]

class LocalDatabaseWorkflowTests(unittest.TestCase):
    def test_isolated_postgres17_with_distinct_volume(self):
        compose = (ROOT / 'docker-compose.yml').read_text()
        self.assertIn('image: postgres:17-alpine', compose)
        self.assertIn('127.0.0.1:55432:5432', compose)
        self.assertIn('postgres17_dev_data', compose)
        self.assertIn('image: postgres:16-alpine', compose)

    def test_local_migration_checks_container_identity(self):
        script = (ROOT / 'backend/scripts/db/migrate-local.cjs').read_text()
        for required in ('pg_control_system()', 'system_identifier', "['port', service, '5432']", 'guard_db.cjs', 'SISUKAS_DISPOSABLE_DB'):
            self.assertIn(required, script)
        self.assertNotIn('docker compose down -v', script)

    def test_backend_accepts_loopback_without_tls(self):
        source = (ROOT / 'backend/src/config/databaseConnection.ts').read_text()
        self.assertIn("'127.0.0.1'", source)
        self.assertIn('const ssl = local ? false', source)
        self.assertIn('rejectUnauthorized: true', source)
        self.assertIn('const ssl = local ? false', source)
        self.assertIn('SISUKAS_DB_TLS_INSECURE has been removed', source)

    def test_npm_and_local_instructions(self):
        pkg = json.loads((ROOT / 'backend/package.json').read_text())
        self.assertEqual(pkg['scripts']['db:migrate:local'], 'node scripts/db/migrate-local.cjs')
        self.assertIn('documentation suite', (ROOT / 'backend/README.md').read_text())
        doc = (ROOT / 'backend/README.md').read_text()
        self.assertIn('docker compose --profile local up -d postgres-dev', doc)
        self.assertIn('npm run db:migrate:local', doc)

    def test_local_api_smoke_seeds_and_cleans_up_only_owned_row(self):
        script = (ROOT / 'backend/scripts/db/smoke-local.cjs').read_text()
        for required in ('pg_control_system()', 'system_identifier', 'course_snapshots',
                         '/api/course-snapshots/status', '/health', 'finally',
                         'DELETE FROM public.course_snapshots', 'docker', 'postgres-dev'):
            self.assertIn(required, script)
        self.assertNotIn('SUPABASE_DB_URL', script)
        pkg = json.loads((ROOT / 'backend/package.json').read_text())
        self.assertEqual(pkg['scripts']['db:smoke:local'], 'node scripts/db/smoke-local.cjs')

    def test_development_database_guard_is_in_backend_pool(self):
        source = (ROOT / 'backend/src/config/database.ts').read_text()
        guard = (ROOT / 'backend/src/config/databaseTarget.ts').read_text()
        self.assertIn('assertDatabaseTarget();', source)
        self.assertIn("import 'dotenv/config'", source)
        self.assertIn('SISUKAS_DB_TARGET', guard)
        self.assertIn('DATABASE_URL', guard)
        self.assertIn('REFUSED', guard)
        self.assertIn("runtime !== 'development'", guard)

if __name__ == '__main__': unittest.main()
