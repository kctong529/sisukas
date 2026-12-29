import importlib.util
import pathlib
import unittest

SCRIPT = pathlib.Path(__file__).resolve().parents[2] / "scripts" / "deployment" / "verify_cloud_run_preview.py"
spec = importlib.util.spec_from_file_location("preview", SCRIPT)
preview = importlib.util.module_from_spec(spec)
spec.loader.exec_module(preview)


def fixture(runtime="test"):
    secrets = preview.TEST_SECRETS if runtime == "test" else preview.PROD_SECRETS
    env = [
        {"name": "ENVIRONMENT", "value": runtime},
        {"name": "CORS_ORIGINS", "value": "https://example.test,https://other.test"},
        {"name": "SISUKAS_DB_TLS_CA_FILE", "value": preview.CA_PATH},
    ]
    for key, name in secrets.items():
        env.append({"name": key, "valueFrom": {"secretKeyRef": {"name": name, "key": "1"}}})
    service = {"status": {"traffic": [
        {"percent": 100, "revisionName": "existing"},
        {"tag": preview.TAG, "percent": 0, "revisionName": "candidate", "url": "https://example.test"},
    ]}}
    revision = {
        "metadata": {"name": "candidate"},
        "spec": {
            "containers": [{"env": env, "volumeMounts": [{"name": "ca", "mountPath": "/etc/sisukas/certs"}]}],
            "volumes": [{"name": "ca", "secret": {"secretName": preview.CA_SECRET}}],
        },
    }
    return service, revision


class PreviewTests(unittest.TestCase):
    def test_test_preview_passes(self):
        service, revision = fixture()
        self.assertEqual(preview.verify_config(service, revision, "test", "https://example.test,https://other.test"), ("https://example.test", []))

    def test_production_requires_all_production_secrets(self):
        service, revision = fixture("production")
        preview.verify_config(service, revision, "production", "https://example.test,https://other.test")
        revision["spec"]["containers"][0]["env"] = [e for e in revision["spec"]["containers"][0]["env"] if e["name"] != "DATABASE_URL"]
        with self.assertRaisesRegex(ValueError, "DATABASE_URL"):
            preview.verify_config(service, revision, "production", "https://example.test,https://other.test")

    def test_rejects_nonzero_traffic(self):
        service, revision = fixture()
        service["status"]["traffic"][1]["percent"] = 1
        with self.assertRaisesRegex(ValueError, "normal traffic"):
            preview.verify_config(service, revision, "test", "https://example.test,https://other.test")

    def test_rejects_plaintext_secret(self):
        service, revision = fixture()
        env = revision["spec"]["containers"][0]["env"]
        next(e for e in env if e["name"] == "DATABASE_URL").update({"value": "not-the-secret"})
        del next(e for e in env if e["name"] == "DATABASE_URL")["valueFrom"]
        with self.assertRaisesRegex(ValueError, "DATABASE_URL"):
            preview.verify_config(service, revision, "test", "https://example.test,https://other.test")

    def test_rejects_insecure_tls_or_missing_ca(self):
        service, revision = fixture()
        revision["spec"]["containers"][0]["env"].append({"name": "SISUKAS_DB_TLS_INSECURE", "value": "1"})
        with self.assertRaisesRegex(ValueError, "Retired TLS"):
            preview.verify_config(service, revision, "test", "https://example.test,https://other.test")
        revision["spec"]["containers"][0]["env"].pop()
        revision["spec"]["volumes"] = []
        with self.assertRaisesRegex(ValueError, "CA secret"):
            preview.verify_config(service, revision, "test", "https://example.test,https://other.test")

    def test_rejects_retired_auth_url(self):
        service, revision = fixture()
        revision["spec"]["containers"][0]["env"].append({"name": "BETTER_AUTH_URL", "value": "https://example.test"})
        with self.assertRaisesRegex(ValueError, "Retired BETTER_AUTH_URL"):
            preview.verify_config(service, revision, "test", "https://example.test,https://other.test")

    def test_backend_deployment_does_not_set_retired_auth_url(self):
        script = SCRIPT.parent / "deploy_cloud_run_preview.sh"
        self.assertNotIn("BETTER_AUTH_URL", script.read_text())

    def test_rejects_broken_cors(self):
        service, revision = fixture()
        with self.assertRaisesRegex(ValueError, "CORS_ORIGINS"):
            preview.verify_config(service, revision, "test", "https://example.test")

    def test_backend_workflow_never_injects_credential_values(self):
        workflow = (SCRIPT.parents[3] / ".github" / "workflows" / "_deploy-backend.yml").read_text()
        for name in ("DATABASE_URL", "BETTER_AUTH_SECRET", "RESEND_API_KEY", "GOOGLE_CLIENT_SECRET", "ADMIN_PASSWORD"):
            self.assertNotIn(f"{name}=${{{{ secrets.", workflow)
        deploy_script = SCRIPT.parent / "deploy_cloud_run_preview.sh"
        script = deploy_script.read_text()
        self.assertIn("--no-traffic", script)
        self.assertIn("--remove-env-vars=DATABASE_URL,BETTER_AUTH_SECRET,ADMIN_PASSWORD", script)
        self.assertIn("--update-secrets", script)
        self.assertIn("deploy_cloud_run_preview.sh", workflow)

    def test_detects_legacy_rogue_env(self):
        service, revision = fixture()
        revision["spec"]["containers"][0]["env"].append({"name": "https://other.test", "value": ""})
        self.assertEqual(preview.verify_config(service, revision, "test", "https://example.test,https://other.test")[1], ["https://other.test"])


if __name__ == "__main__":
    unittest.main()
