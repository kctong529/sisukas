#!/usr/bin/env node
/** #197: intentionally no shared-database migration or push from npm scripts. */
const fs = require('node:fs');
const path = require('node:path');
const crypto = require('node:crypto');
const { spawnSync } = require('node:child_process');
const { URL } = require('node:url');
const backend = path.resolve(__dirname, '../..');
const canonical = path.join(backend, 'drizzle/migrations');
function fail(message) { console.error(`REFUSED (#197): ${message}`); process.exit(2); }
const mode = process.argv[2];
if (!['generate', 'migrate', 'push', 'studio'].includes(mode) || process.argv.length !== 3)
  fail('Use npm run db:generate or db:migrate; no arbitrary arguments supported');
if (mode === 'push' || mode === 'studio') fail(`${mode} is disabled in the shared-database recovery workflow`);
const journal = JSON.parse(fs.readFileSync(path.join(canonical, 'meta/_journal.json'),'utf8'));
const manifest = JSON.parse(fs.readFileSync(path.join(canonical, 'baseline-manifest.json'),'utf8'));
if (journal.entries.length !== 2 || manifest.migrations.length !== 2 ||
    journal.entries.some((e,i) => e.tag !== manifest.migrations[i].tag || e.when !== manifest.migrations[i].when))
  fail('Unexpected canonical baseline journal');
for (const item of manifest.migrations) {
  const actual = crypto.createHash('sha256').update(fs.readFileSync(path.join(canonical, `${item.tag}.sql`))).digest('hex');
  if (actual !== item.sha256) fail(`Canonical SQL checksum mismatch for ${item.tag}`);
}
for (const number of ['0000','0001']) {
  const file = path.join(canonical, `meta/${number}_snapshot.json`);
  if (!fs.existsSync(file)) fail(`Missing reviewed ${number} snapshot. Run snapshot export/validation first`);
}
const pre = JSON.parse(fs.readFileSync(path.join(canonical,'meta/0000_snapshot.json'),'utf8'));
const post = JSON.parse(fs.readFileSync(path.join(canonical,'meta/0001_snapshot.json'),'utf8'));
if (pre.version !== '7' || post.version !== '7' || pre.dialect !== 'postgresql' || post.dialect !== 'postgresql' || post.prevId !== pre.id)
  fail('Canonical snapshot version/linkage mismatch');
if (mode === 'migrate') {
  if (process.env.SISUKAS_DISPOSABLE_DB !== '1') fail('Live migration disabled. Disposable-only SISUKAS_DISPOSABLE_DB=1 required');
  if (!process.env.DATABASE_URL) fail('Explicit disposable DATABASE_URL required');
  let url;
  try { url = new URL(process.env.DATABASE_URL); } catch { fail('Invalid DATABASE_URL'); }
  if (!['postgres:', 'postgresql:'].includes(url.protocol) ||
      !['localhost','127.0.0.1','::1','[::1]'].includes(url.hostname) ||
      !url.port || !url.pathname || url.pathname === '/')
    fail('Only explicitly ported loopback PostgreSQL URL with a database name is allowed');
  // Strong warning: loopback can still forward to a remote database. This is a
  // disposable operator-only command, NOT a foolproof production guard.
} else if (process.env.SISUKAS_DISPOSABLE_DB === '1') {
  fail('Generation should not run with a database connection enabled');
}
const bin = path.join(backend, 'node_modules/drizzle-kit/bin.cjs');
if (!fs.existsSync(bin)) fail('Run npm install in backend before migration commands');
const env = { ...process.env };
if (mode === 'generate') {
  for (const key of ['DATABASE_URL','DIRECT_URL','SUPABASE_DB_URL']) delete env[key];
}
const result = spawnSync(process.execPath,[bin,mode,'--config=drizzle.config.cjs'],{
  cwd:backend, env, stdio:'inherit'
});
if (result.error) fail(result.error.message);
process.exit(result.status ?? 1);
