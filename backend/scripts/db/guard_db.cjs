#!/usr/bin/env node
/** Guard ordinary migration commands against unintended shared-database writes. */
'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { URL } = require('node:url');
const { loadHistory } = require('./migration_history.cjs');

const backend = path.resolve(__dirname, '../..');
const canonical = path.join(backend, 'drizzle/migrations');
const mode = process.argv[2];
const custom = mode === 'generate-custom';
const customName = process.argv[3];

function fail(message) {
  console.error(`REFUSED (#197): ${message}`);
  process.exit(2);
}

// Only explicit, known commands are permitted. Arbitrary Drizzle Kit options
// must not be forwarded through this script.
if (
  !['generate', 'generate-custom', 'migrate', 'push', 'studio'].includes(mode) ||
  (custom
    ? process.argv.length !== 4 || !/^[a-z][a-z0-9_-]{1,63}$/.test(customName)
    : process.argv.length !== 3)
) {
  fail('Use db:generate, db:generate:custom -- <safe-name>, or guarded db:migrate');
}

if (mode === 'push' || mode === 'studio') {
  fail(`${mode} is disabled in the shared-database recovery workflow`);
}

let previousHistory;
try {
  previousHistory = loadHistory(canonical);
} catch (error) {
  fail(error.message);
}

if (mode === 'migrate') {
  // Local disposable execution is separate from the manually approved Test
  // operator workflow. A loopback URL is not sufficient proof of isolation:
  // operators must also ensure the port is not a tunnel to a shared database.
  if (process.env.SISUKAS_DISPOSABLE_DB !== '1') {
    fail('Live migration disabled. Disposable-only SISUKAS_DISPOSABLE_DB=1 required');
  }
  if (!process.env.DATABASE_URL) {
    fail('Explicit disposable DATABASE_URL required');
  }

  let url;
  try {
    url = new URL(process.env.DATABASE_URL);
  } catch {
    fail('Invalid DATABASE_URL');
  }

  if (
    !['postgres:', 'postgresql:'].includes(url.protocol) ||
    !['localhost', '127.0.0.1', '::1', '[::1]'].includes(url.hostname) ||
    !url.port || !url.pathname || url.pathname === '/'
  ) {
    fail('Only explicitly ported loopback PostgreSQL URL with a database name is allowed');
  }
} else if (process.env.SISUKAS_DISPOSABLE_DB === '1') {
  fail('Generation should not run with a database connection enabled');
}

const bin = path.join(backend, 'node_modules/drizzle-kit/bin.cjs');
if (!fs.existsSync(bin)) {
  fail('Run npm install in backend before migration commands');
}

const env = { ...process.env };
if (mode === 'generate' || custom) {
  // Generation reads local TypeScript schema only; inherited credentials are
  // unnecessary and must not reach Drizzle Kit during code generation.
  for (const key of ['DATABASE_URL', 'DIRECT_URL', 'SUPABASE_DB_URL']) {
    delete env[key];
  }
}

const args = [
  bin,
  custom ? 'generate' : mode,
  '--config=drizzle.config.cjs',
  ...(custom ? ['--custom', `--name=${customName}`] : []),
];
const result = spawnSync(process.execPath, args, {
  cwd: backend,
  env,
  stdio: 'inherit',
});

if (result.error) {
  fail(result.error.message);
}
if (result.status !== 0) {
  process.exit(result.status ?? 1);
}

if (mode === 'generate' || custom) {
  // The recovered baseline clears the connection's search_path. Drizzle Kit
  // emits unqualified CREATE TABLE statements, so newly generated migrations
  // must explicitly restore public before their first SQL statement.
  // Never rewrite one of the already recorded migration files.
  const journal = JSON.parse(
    fs.readFileSync(path.join(canonical, 'meta/_journal.json'), 'utf8'),
  );
  const prefix = 'SET search_path TO public;\n--> statement-breakpoint\n';

  for (const entry of journal.entries.slice(previousHistory.length)) {
    const file = path.join(canonical, `${entry.tag}.sql`);
    const sql = fs.readFileSync(file, 'utf8');
    if (!sql.startsWith(prefix)) {
      fs.writeFileSync(file, prefix + sql);
    }
    console.log(`Normalized search_path for new migration: ${entry.tag}`);
  }

  // Recheck the immutable prefix and the complete append-only history after
  // modifying generated files. Do not silently accept malformed metadata.
  try {
    loadHistory(canonical);
  } catch (error) {
    fail(error.message);
  }
}

process.exit(0);
