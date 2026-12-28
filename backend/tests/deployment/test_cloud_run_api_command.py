"""Offline checks for common Cloud Run API deployment argument handling."""
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[3]
SCRIPT = ROOT / '.github/scripts/deploy_cloud_run_api.sh'
CORS = 'https://test.sisukas.eu,https://sisukas-test.fly.dev,http://localhost:5173'


class ApiDeploymentTests(unittest.TestCase):
    def run_deploy(self, service):
        with tempfile.TemporaryDirectory() as work:
            bin_dir = Path(work) / 'bin'
            bin_dir.mkdir()
            output = Path(work) / 'args.json'
            fake_gcloud = bin_dir / 'gcloud'
            fake_gcloud.write_text('''#!/usr/bin/env python3
import json, os, sys
if sys.argv[1:4] == ['run', 'services', 'describe']:
    print('https://example.run.app')
else:
    with open(os.environ['GCLOUD_CAPTURE_PATH'], 'w') as f:
        json.dump(sys.argv[1:], f)
''')
            fake_gcloud.chmod(0o755)
            (bin_dir / 'curl').write_text('#!/bin/sh\nexit 0\n')
            (bin_dir / 'curl').chmod(0o755)
            (bin_dir / 'sleep').write_text('#!/bin/sh\nexit 0\n')
            (bin_dir / 'sleep').chmod(0o755)
            env = dict(os.environ, PATH=f'{bin_dir}:{os.environ["PATH"]}',
                       GCLOUD_CAPTURE_PATH=str(output), GCP_PROJECT='sisukas-fastapi',
                       GCP_REGION='europe-north1', GCP_SERVICE=service,
                       DEPLOY_ENV='test', SOURCE_DIR='./filters-api/' if 'filters' in service else './sisu-wrapper/',
                       SERVICE_NAME='sisukas-filters-api' if 'filters' in service else 'sisu-wrapper-api',
                       GCS_BUCKET_NAME='bucket-test', AALTO_COURSE_API_KEY='fake-key',
                       CORS_ORIGINS=CORS, GIT_COMMIT_SHA='abcd1234', BUILD_TIME_ISO='2026-11-30T00:00:00Z')
            result = subprocess.run(['bash', str(SCRIPT)], cwd=ROOT, env=env,
                                    capture_output=True, text=True)
            args = json.loads(output.read_text()) if output.exists() else None
            return result, args

    def test_both_apis_preserve_all_cors_origins(self):
        for service in ('sisukas-filters-api-test', 'sisu-wrapper-api-test'):
            with self.subTest(service=service):
                result, args = self.run_deploy(service)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(args.count('--set-env-vars'), 1)
                self.assertNotIn('--update-env-vars', args)
                arg = args[args.index('--set-env-vars') + 1]
                self.assertTrue(arg.startswith('^|^'))
                self.assertIn(f'|CORS_ORIGINS={CORS}', arg)
                self.assertIn('--allow-unauthenticated', args)
                self.assertNotIn('--no-traffic', args)


if __name__ == '__main__':
    unittest.main()
