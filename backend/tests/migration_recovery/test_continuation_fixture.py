"""Offline guardrails for Drizzle 0.45.x disposable continuation fixture."""
import importlib.util
import tempfile
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parents[2] / 'scripts' / 'migration_recovery'
spec = importlib.util.spec_from_file_location('prepare_continuation', HERE / 'prepare_continuation.py')
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)


class ContinuationFixtureTest(unittest.TestCase):
    def test_pinned_input_and_monotonic_timestamps(self):
        self.assertLess(module.BASE, module.INDEX)
        self.assertLess(module.INDEX, module.PROBE)
        self.assertGreater(module.BASE, 1771736529154)  # historical 0001
        self.assertIn('checksum changed', (HERE / 'prepare_continuation.py').read_text())

    def test_refuses_unpinned_baseline(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            baseline = root / 'baseline.sql'
            baseline.write_text('-- unreviewed')
            index = root / '0006.sql'
            index.write_text('-- unreviewed')
            with self.assertRaisesRegex(ValueError, 'checksum'):
                module.prepare(baseline, index, root / 'migrations')

    def test_harness_is_docker_only(self):
        shell = (Path(__file__).resolve().parent / 'docker' / 'test_disposable_drizzle_continuation.sh').read_text()
        for required in ('--network "container:$container"', 'node:22-bookworm', 'postgres:17',
                         'trap cleanup EXIT', 'test_disposable_drizzle_continuation',
                         'Negative test: future watermark'):
            self.assertIn(required, shell)
        for forbidden in ('DATABASE_URL', '--network host', '-p 5432:', 'PGHOST'):
            self.assertNotIn(forbidden, shell)

    def test_runner_uses_real_drizzle_twice(self):
        js = (HERE / 'verify_continuation.cjs').read_text()
        self.assertIn("require('drizzle-orm/node-postgres/migrator')", js)
        self.assertIn('pass <= 2', js)
        self.assertIn('await migrate(db, { migrationsFolder: folder })', js)
        self.assertIn('assertState(expected)', js)

    def test_dependency_verification_uses_public_npm_interface(self):
        shell = (
            Path(__file__).resolve().parent / 'docker' / 'test_disposable_drizzle_continuation.sh'
        ).read_text()

        self.assertIn(
            'npm ls drizzle-orm drizzle-kit pg --depth=0',
            shell,
        )
        self.assertNotIn(
            'require(\\"drizzle-orm/package.json\\")',
            shell,
        )

if __name__ == '__main__':
    unittest.main()
