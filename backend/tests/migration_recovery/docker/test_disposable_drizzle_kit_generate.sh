#!/usr/bin/env bash
# #197: Drizzle Kit generate snapshot probe. No database or external DB URL is used.
set -Eeuo pipefail
[[ $# -eq 0 || ( $# -eq 1 && "$1" == '--export-snapshots' ) ]] || { echo 'Usage: test_disposable_drizzle_kit_generate.sh [--export-snapshots]' >&2; exit 2; }
export_snapshots=0
[[ $# -eq 0 ]] || export_snapshots=1
command -v docker >/dev/null || { echo 'Docker is required' >&2; exit 2; }
command -v python3 >/dev/null || { echo 'Python 3 is required' >&2; exit 2; }
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
recovery="$root/backend/scripts/migration_recovery"
canonical="$root/backend/drizzle/migrations"
schema="$root/backend/src/db/schema.ts"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
unset DATABASE_URL DIRECT_URL SUPABASE_DB_URL PGHOST PGPORT PGUSER PGPASSWORD PGDATABASE
cp "$schema" "$work/schema.ts"
cat > "$work/package.json" <<'JSON'
{"name":"sisukas-197-generation-probe","private":true,"version":"0.0.0","dependencies":{"drizzle-orm":"0.45.4","drizzle-kit":"0.31.8"}}
JSON
cat > "$work/drizzle.config.cjs" <<'JS'
const { defineConfig } = require('drizzle-kit');
module.exports = defineConfig({ dialect:'postgresql', schema:'./schema.ts', out:'./generated' });
JS
cat > "$work/drizzle.canonical.config.cjs" <<'JS'
const { defineConfig } = require('drizzle-kit');
module.exports = defineConfig({ dialect:'postgresql', schema:'./schema.ts', out:'./canonical' });
JS
node_run() {
 docker run --rm --network bridge -u "$(id -u):$(id -g)" \
  -e npm_config_cache=/work/.npm \
  -v "$work:/work" -w /work node:22-bookworm sh -c "$1"
}
echo '== Install pinned Drizzle tools in disposable node workspace =='
node_run 'npm install --ignore-scripts --no-audit --no-fund --save-exact >/dev/null && npm ls drizzle-kit drizzle-orm --depth=0'
echo '== Generate initial snapshot from current schema.ts =='
node_run './node_modules/.bin/drizzle-kit generate --config=drizzle.config.cjs'
[[ -f "$work/generated/meta/0000_snapshot.json" ]] || { echo 'Missing generated v7 snapshot' >&2; exit 1; }
echo '== Build staged canonical snapshots (no repo writes) =='
python3 "$recovery/prepare_snapshot_probe.py" \
 --generated "$work/generated/meta/0000_snapshot.json" \
 --canonical "$canonical" --output "$work/canonical"
initial_count="$(find "$work/canonical" -maxdepth 1 -name '*.sql' | wc -l | tr -d ' ')"
[[ "$initial_count" == 2 ]] || { echo 'Canonical staged migration count mismatch' >&2; exit 1; }
echo '== Generate again: existing canonical snapshot should be a no-op =='
node_run './node_modules/.bin/drizzle-kit generate --config=drizzle.canonical.config.cjs'
[[ "$(find "$work/canonical" -maxdepth 1 -name '*.sql' | wc -l | tr -d ' ')" == 2 ]] || {
 echo 'Unexpected migration generated from unchanged schema.ts' >&2; exit 1;
}
echo '== Add disposable table to schema clone; expect one additive migration =='
cat >> "$work/schema.ts" <<'TS'

// #197 disposable-only migration generation probe; never copy to repo.
export const sisukas197GenerationProbe = pgTable("sisukas_197_generation_probe", {
  id: text("id").primaryKey(),
});
TS
node_run './node_modules/.bin/drizzle-kit generate --config=drizzle.canonical.config.cjs'
python3 - "$work/canonical" <<'PYTHON'
import pathlib,sys,re
folder=pathlib.Path(sys.argv[1])
files=sorted(folder.glob('*.sql'))
if len(files)!=3: raise SystemExit(f'Expected exactly 3 SQL files, got {len(files)}')
new=[p for p in files if p.name not in ('0000_sisukas_baseline.sql','0001_provider_identity.sql')]
if len(new)!=1: raise SystemExit('No unique generated probe migration')
sql=new[0].read_text()
if 'CREATE TABLE' not in sql or 'sisukas_197_generation_probe' not in sql:
 raise SystemExit('Generated migration does not create probe table')
if re.search(r'\b(DROP|ALTER|TRUNCATE|DELETE|UPDATE)\b',sql,re.I):
 raise SystemExit('Unexpected destructive or unrelated generated SQL')
if len(re.findall(r'CREATE TABLE',sql,re.I))!=1:
 raise SystemExit('Unexpected multiple table creations')
print('PASS: new schema table generated exactly one additive migration: '+new[0].name)
PYTHON
echo '== No-op rerun after generated probe migration =='
node_run './node_modules/.bin/drizzle-kit generate --config=drizzle.canonical.config.cjs'
[[ "$(find "$work/canonical" -maxdepth 1 -name '*.sql' | wc -l | tr -d ' ')" == 3 ]] || {
 echo 'Unexpected additional migration on unchanged probe schema' >&2; exit 1;
}
if [[ "$export_snapshots" == 1 ]]; then
  echo '== Export the validated snapshot pair to the canonical folder =='
  python3 - "$work/canonical/meta" "$canonical/meta" <<'PYTHON'
from pathlib import Path
import sys
src, dst = map(Path, sys.argv[1:])
for name in ('0000_snapshot.json','0001_snapshot.json'):
    if (dst/name).exists():
        raise SystemExit(f'REFUSED: snapshot already exists: {dst/name}')
# Exclusive create; never silently overwrite an existing reviewed snapshot.
created=[]
try:
    for name in ('0000_snapshot.json','0001_snapshot.json'):
        with (dst/name).open('x') as out:
            created.append(dst/name)
            out.write((src/name).read_text())
except Exception:
    for p in created: p.unlink(missing_ok=True)
    raise
print('PASS: exported validated canonical snapshot pair; review and commit both files')
PYTHON
fi
echo 'PASS: disposable Drizzle Kit v7 canonical snapshots and incremental generation'
