#!/usr/bin/env bash
# Maintained integration smoke tests. Every child harness creates its own disposable PG17 container.
set -euo pipefail
cd "$(dirname "$0")/../../../.."
for script in \
  test_disposable_backend_commands.sh \
  test_disposable_append_only.sh \
  test_disposable_canonical.sh \
  test_disposable_supabase_security.sh \
  test_disposable_test_commit.sh; do
  echo "== #197 disposable smoke: $script =="
  bash "backend/tests/migration_recovery/docker/$script"
done
echo 'PASS: disposable migration smoke suite'
