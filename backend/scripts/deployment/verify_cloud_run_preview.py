#!/usr/bin/env python3
"""Read-only inspection of a zero-traffic Cloud Run preview. Never prints secrets."""

import json
import os
import subprocess
import sys
import urllib.error
import urllib.request

TAG = "ci-preview"
CA_PATH = "/etc/sisukas/certs/supabase-root.crt"
CA_SECRET = "sisukas-supabase-root-ca"
TEST_SECRETS = {
    "DATABASE_URL": "sisukas-test-database-url",
    "BETTER_AUTH_SECRET": "sisukas-test-better-auth-secret",
    "RESEND_API_KEY": "sisukas-test-resend-api-key",
    "GOOGLE_CLIENT_SECRET": "sisukas-test-google-client-secret",
    "ADMIN_PASSWORD": "sisukas-test-admin-password",
}
PROD_SECRETS = {
    "DATABASE_URL": "sisukas-prod-database-url",
    "BETTER_AUTH_SECRET": "sisukas-prod-better-auth-secret",
    "RESEND_API_KEY": "sisukas-prod-resend-api-key",
    "ADMIN_PASSWORD": "sisukas-prod-admin-password",
}


def require(condition, message):
    if not condition:
        raise ValueError(message)


def verify_config(service, revision, runtime, cors):
    matches = [t for t in service.get("status", {}).get("traffic", []) if t.get("tag") == TAG]
    require(len(matches) == 1, "Missing or ambiguous zero-traffic preview tag")
    target = matches[0]
    require(target.get("percent", 0) == 0, "Refusing: preview receives normal traffic")
    require(target.get("revisionName"), "Preview revision name absent")
    require(revision.get("metadata", {}).get("name") == target["revisionName"], "Revision mismatch")
    containers = revision.get("spec", {}).get("containers", [])
    require(len(containers) == 1, "Expected one backend container")
    container = containers[0]
    env = {e["name"]: e for e in container.get("env", [])}
    require(env.get("ENVIRONMENT", {}).get("value") == runtime, "Unexpected runtime environment")
    require(env.get("SISUKAS_DB_TLS_CA_FILE", {}).get("value") == CA_PATH, "Missing CA path")
    require("SISUKAS_DB_TLS_INSECURE" not in env, "Retired TLS override present")
    require("BETTER_AUTH_URL" not in env, "Retired BETTER_AUTH_URL present")
    require(env.get("CORS_ORIGINS", {}).get("value") == cors, "CORS_ORIGINS was split or changed")
    secrets = TEST_SECRETS if runtime == "test" else PROD_SECRETS
    for name, secret in secrets.items():
        ref = env.get(name, {}).get("valueFrom", {}).get("secretKeyRef", {})
        require(ref.get("name") == secret, f"{name} is not backed by expected Secret Manager secret")
    mounts = container.get("volumeMounts", [])
    volumes = {v["name"]: v for v in revision.get("spec", {}).get("volumes", [])}
    require(any(
        m.get("mountPath") == CA_PATH.rsplit("/", 1)[0]
        and volumes.get(m.get("name"), {}).get("secret", {}).get("secretName") == CA_SECRET
        for m in mounts
    ), "Supabase CA secret not mounted at expected directory")
    rogue = [name for name in env if name.startswith("http://") or name.startswith("https://")]
    return target["url"], rogue


def gcloud_json(*args):
    out = subprocess.check_output(["gcloud", "run", *args, "--format=json"], text=True)
    return json.loads(out)


def main():
    project = os.environ["GCP_PROJECT"]
    region = os.environ["GCP_REGION"]
    name = os.environ["GCP_SERVICE"]
    runtime = os.environ["EXPECTED_RUNTIME"]
    cors = os.environ["EXPECTED_CORS_ORIGINS"]
    require(runtime in {"test", "production"}, "Unexpected environment")
    service = gcloud_json("services", "describe", name, "--project", project, "--region", region)
    targets = [t for t in service.get("status", {}).get("traffic", []) if t.get("tag") == TAG]
    require(len(targets) == 1 and targets[0].get("revisionName"), "Missing preview revision")
    revision = gcloud_json("revisions", "describe", targets[0]["revisionName"], "--project", project, "--region", region)
    url, rogue = verify_config(service, revision, runtime, cors)
    with urllib.request.urlopen(url + "/health", timeout=25) as response:
        require(response.status == 200, "Preview health status is not HTTP 200")
        payload = json.load(response)
    require(payload.get("status") == "ok", "Preview health not OK")
    require(payload.get("environment") == runtime, "Health response runtime mismatch")
    require(any(c.get("name") == "database" and c.get("status") == "ok" for c in payload.get("checks", [])), "Preview database health not OK")
    print("PASS: preview has 0% normal traffic, expected secret references, verified TLS settings and healthy database")
    if rogue:
        print(f"WARNING: {len(rogue)} legacy URL-named environment entries remain; clean up in a separate reviewed config revision")


if __name__ == "__main__":
    try:
        main()
    except (ValueError, KeyError, subprocess.CalledProcessError, urllib.error.URLError, TimeoutError) as exc:
        print("FAIL: Cloud Run preview verification failed:", exc, file=sys.stderr)
        sys.exit(1)
