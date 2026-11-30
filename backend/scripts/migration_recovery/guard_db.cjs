#!/usr/bin/env node
/** #197: intentionally no shared-database migration or push from npm scripts. */
const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { URL } = require('node:url');
const backend = path.resolve(__dirname, '../..');
const canonical = path.join(backend, 'drizzle/migrations');
function fail(message) { console.error(`REFUSED (#197): ${message}`); process.exit(2); }
const mode = process.argv[2];
const custom = mode === 'generate-custom';
const customName = process.argv[3];
if (!['generate', 'generate-custom', 'migrate', 'push', 'studio'].includes(mode) ||
    (custom ? process.argv.length !== 4 || !/^[a-z][a-z0-9_-]{1,63}$/.test(customName) : process.argv.length !== 3))
  fail('Use db:generate, db:generate:custom -- <safe-name>, or guarded db:migrate');
if (mode === 'push' || mode === 'studio') fail(`${mode} is disabled in the shared-database recovery workflow`);
let previousHistory;
try { previousHistory = require('./migration_history.cjs').loadHistory(canonical); }
catch (error) { fail(error.message); }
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
if (mode === 'generate' || custom) {
  for (const key of ['DATABASE_URL','DIRECT_URL','SUPABASE_DB_URL']) delete env[key];
}
const result = spawnSync(process.execPath,[bin,custom ? 'generate' : mode,'--config=drizzle.config.cjs', ...(custom ? ['--custom', `--name=${customName}`] : [])],{
  cwd:backend, env, stdio:'inherit'
});
if (result.error) fail(result.error.message);
if (result.error || result.status !== 0) process.exit(result.status ?? 1);
if (mode === 'generate' || custom) {
  // The immutable recovered baseline sets search_path to '' at session scope.
  // Drizzle Kit emits unqualified CREATE TABLE statements for pgTable().
  // Prefix only newly generated migrations so fresh bootstraps and upgrades
  // work in one migrator invocation; never alter already applied SQL.
  const journal = JSON.parse(fs.readFileSync(path.join(canonical, 'meta/_journal.json'), 'utf8'));
  for (const entry of journal.entries.slice(previousHistory.length)) {
    const file = path.join(canonical, `${entry.tag}.sql`);
    const sql = fs.readFileSync(file, 'utf8');
    const prefix = 'SET search_path TO public;\n--> statement-breakpoint\n';
    if (!sql.startsWith(prefix)) fs.writeFileSync(file, prefix + sql);
    console.log(`Normalized search_path for new migration: ${entry.tag}`);
  }
  try { require('./migration_history.cjs').loadHistory(canonical); }
  catch (error) { fail(error.message); }
}
process.exit(0);
