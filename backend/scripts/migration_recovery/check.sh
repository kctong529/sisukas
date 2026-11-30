#!/usr/bin/env bash
# Safe contributor check: offline regression tests and no-op migration generation.
set -euo pipefail
backend="$(cd "$(dirname "$0")/../.." && pwd)"
root="$(cd "$backend/.." && pwd)"
cd "$root"
python3 -m unittest discover -s backend/tests/migration_recovery -v
# Enforce that no generated migration or metadata was changed during validation.
before="$(git status --porcelain --untracked-files=all -- backend/drizzle/migrations)"
cd "$backend"
npm run db:generate
cd "$root"
after="$(git status --porcelain --untracked-files=all -- backend/drizzle/migrations)"
if [[ "$before" != "$after" ]]; then
  echo 'ERROR: db:check generated or modified migrations; review and commit intended changes.' >&2
  git status --short -- backend/drizzle/migrations >&2
  exit 1
fi
echo 'PASS: database regression tests and canonical generation no-op'
