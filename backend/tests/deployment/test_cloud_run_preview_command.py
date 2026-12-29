"""Offline regression checks for Cloud Run preview argument serialization."""

import json
import os
import pathlib
import subprocess
import tempfile
import unittest

SCRIPT = pathlib.Path(__file__).resolve().parents[2] / 'scripts/deployment/deploy_cloud_run_preview.sh'
CORS = 'https://test.sisukas.eu,https://sisukas-test.fly.dev,http://localhost:5173'


class CloudRunPreviewCommandTests(unittest.TestCase):
    def run_deploy(self, environment='test', cors=CORS):
        with tempfile.TemporaryDirectory() as work:
            fake_bin = pathlib.Path(work) / 'bin'
            fake_bin.mkdir()
            output = pathlib.Path(work) / 'args.json'
            gcloud = fake_bin / 'gcloud'
            gcloud.write_text('''#!/usr/bin/env python3
import json, os, sys
with open(os.environ['GCLOUD_CAPTURE_PATH'], 'w') as f:
    json.dump(sys.argv[1:], f)
''')
            gcloud.chmod(0o755)
            env = dict(os.environ, PATH=f'{fake_bin}:{os.environ["PATH"]}',
                       GCLOUD_CAPTURE_PATH=str(output), GCP_PROJECT='sisukas-fastapi',
                       GCP_REGION='europe-north1', GCP_SERVICE='sisukas-backend-test',
                       DEPLOY_ENV=environment, APP_VERSION='v0.9.0',
                       GIT_COMMIT_SHA='abcd1234', BUILD_TIME_ISO='2026-11-30T00:00:00Z',
                       FRONTEND_URL='https://test.sisukas.eu',
                       BACKEND_URL='https://api.test.sisukas.eu',
                       SISU_WRAPPER_BASE_URL='https://sisu-wrapper-api-test.sisukas.eu',
                       CORS_ORIGINS=cors, GOOGLE_OAUTH_ENABLED='true',
                       ADMIN_USERNAME='test-admin', GOOGLE_CLIENT_ID='test-client-id')
            result = subprocess.run(['bash', str(SCRIPT)], cwd=work, env=env,
                                    capture_output=True, text=True)
            args = json.loads(output.read_text()) if output.exists() else None
            return result, args

    def test_test_preview_preserves_comma_separated_cors(self):
        result, args = self.run_deploy()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(args.count('--set-env-vars'), 1)
        env_arg = args[args.index('--set-env-vars') + 1]
        self.assertTrue(env_arg.startswith('^|^'))
        self.assertIn(f'|CORS_ORIGINS={CORS}|', env_arg)
        self.assertNotIn('BETTER_AUTH_URL=', env_arg)
        self.assertIn('--no-traffic', args)
        self.assertEqual(args[args.index('--tag')+1], 'ci-preview')
        secret_arg = args[args.index('--update-secrets') + 1]
        self.assertIn('DATABASE_URL=sisukas-test-database-url:1', secret_arg)
        self.assertIn('/etc/sisukas/certs/supabase-root.crt=', secret_arg)
        self.assertNotIn('--remove-env-vars=DATABASE_URL,BETTER_AUTH_SECRET,ADMIN_PASSWORD', args)

    def test_production_keeps_existing_secret_migration_flags(self):
        result, args = self.run_deploy('production')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('--no-traffic', args)
        self.assertIn('--min-instances=1', args)
        self.assertIn('--remove-env-vars=DATABASE_URL,BETTER_AUTH_SECRET,ADMIN_PASSWORD', args)
        self.assertIn('DATABASE_URL=sisukas-prod-database-url:2',
                      args[args.index('--update-secrets') + 1])

    def test_rejects_delimiter_in_cors_without_running_gcloud(self):
        result, args = self.run_deploy(cors='https://test.sisukas.eu|invalid')
        self.assertNotEqual(result.returncode, 0)
        self.assertIsNone(args)


if __name__ == '__main__':
    unittest.main()
