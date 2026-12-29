#!/usr/bin/env node
/** Operator-controlled migration planning and execution for Supabase Test only. */
'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { URL } = require('node:url');
const { loadHistory } = require('./migration_history.cjs');
const { loadRemoteEnv } = require('./load_remote_env.cjs');

const backend = path.resolve(__dirname, '../..');
const folder = path.join(backend, 'drizzle/migrations');
const mode = process.argv[2];
const requestedTag = process.argv[3];

function fail(message) {
  throw Error(`REFUSED (Test migration): ${message}`);
}

function required(name) {
  const value = process.env[name];
  if (!value) fail(`${name} is required`);
  return value;
}

function plan(history, existing) {
  // The one-time recovery process must finish before this routine workflow
  // can be used. Never reinterpret an unknown journal as an empty database.
  if (existing.length < 2) {
    fail('Test canonical journal not adopted; never run one-time adoption through this command');
  }
  if (existing.length > history.length) {
    fail('Database contains migrations absent from this checkout');
  }

  for (let i = 0; i < existing.length; i++) {
    if (existing[i].stamp !== String(history[i].when) || existing[i].hash !== history[i].sha256) {
      fail(`Database journal mismatch at position ${i}; manual investigation required`);
    }
  }

  return history.slice(existing.length);
}

async function main() {
  // Production has a separate historical journal and a pending #218 change;
  // this command must not be generalized into a Production migrator.
  if (mode === 'refuse-production') {
    fail('Production history is not reconciled; #218 and baseline adoption require independent authorization');
  }
  if (!['plan', 'verify', 'apply'].includes(mode)) {
    fail('Supported modes: plan, verify, apply');
  }
  if (mode !== 'apply' && requestedTag) fail('Unexpected tag');
  if (mode === 'apply' && (!requestedTag || process.argv.length !== 4)) {
    fail('Supply exactly one reviewed migration tag');
  }

  loadRemoteEnv('test');

  const { Pool } = require('pg');
  const { drizzle } = require('drizzle-orm/node-postgres');
  const { migrate } = require('drizzle-orm/node-postgres/migrator');
  const history = loadHistory(folder);
  const rawUrl = required('TEST_DATABASE_URL');

  let u;
  try {
    u = new URL(rawUrl);
  } catch {
    fail('Invalid Test URL');
  }

  if (
    !['postgres:', 'postgresql:'].includes(u.protocol) ||
    ['localhost', '127.0.0.1', '::1', '[::1]'].includes(u.hostname)
  ) {
    fail('Expected a remote Test PostgreSQL connection');
  }

  // Independently verified target identity must match both the connection URL
  // and the live PostgreSQL server. HTTPS/TLS bypasses are never accepted.
  const expectedHost = required('SISUKAS_EXPECTED_TEST_HOST');
  const expectedRef = required('SISUKAS_EXPECTED_TEST_PROJECT_REF');
  const expectedServer = required('SISUKAS_EXPECTED_TEST_SERVER');
  if (
    u.hostname !== expectedHost || !/^[a-z0-9]{12,32}$/.test(expectedRef) ||
    !(u.hostname.includes(expectedRef) || decodeURIComponent(u.username).includes(expectedRef))
  ) {
    fail('Test project reference and hostname must match the independently verified connection settings');
  }
  if (!expectedServer || expectedServer.includes('/')) {
    fail('Expected server must be host(inet_server_addr()), without CIDR suffix');
  }
  if (process.env.SISUKAS_DB_TLS_INSECURE === '1') fail('Insecure TLS is prohibited');
  if (['disable'].includes(u.searchParams.get('sslmode')?.toLowerCase())) {
    fail('TLS may not be disabled');
  }
  if (['sslrootcert', 'sslkey', 'sslcert'].some(x => u.searchParams.has(x))) {
    fail('SSL URL options could override the trusted CA');
  }

  u.searchParams.delete('sslmode');
  const ca = fs.readFileSync(required('SISUKAS_DB_TLS_CA_FILE'), 'utf8');
  const pool = new Pool({
    connectionString: u.toString(),
    ssl: { ca, rejectUnauthorized: true },
    max: 1,
    connectionTimeoutMillis: 10000,
    idleTimeoutMillis: 5000,
  });

  try {
    const { rows: [identity] } = await pool.query(`SELECT current_database() AS database, current_user AS role,
      host(inet_server_addr()) AS server, inet_server_port() AS port,
      current_setting('server_version_num')::integer AS version`);
    if (
      identity.database !== 'postgres' || identity.role !== 'postgres' ||
      identity.server !== expectedServer || identity.port !== 5432 ||
      identity.version < 170000 || identity.version >= 180000
    ) {
      fail('Live server identity does not match the independently verified Supabase Test target');
    }

    const { rows: [status] } = await pool.query(
      "SELECT to_regclass('drizzle.__drizzle_migrations') IS NOT NULL AS journal",
    );
    if (!status.journal) fail('Canonical Test adoption has not been performed');

    const { rows } = await pool.query(`SELECT hash, created_at::text AS stamp
      FROM drizzle.__drizzle_migrations ORDER BY created_at, id`);
    const pending = plan(history, rows);
    console.log(`Test project ${expectedRef}; PostgreSQL ${identity.version}; recorded ${rows.length}; pending ${pending.length}`);
    for (const item of pending) {
      console.log(`PENDING ${item.tag} created_at=${item.when} sha256=${item.sha256}`);
    }

    if (mode === 'verify') {
      if (pending.length) fail('Pending migrations remain; database not fully caught up');
      console.log('PASS: Test journal matches all versioned migrations');
      return;
    }
    if (mode === 'plan') {
      console.log('READ-ONLY PLAN: no SQL executed');
      return;
    }

    // Apply is intentionally limited to exactly one reviewed migration.
    // Any unexpected second pending migration requires manual review first.
    if (pending.length !== 1 || pending[0].tag !== requestedTag) {
      fail('Apply requires exactly one pending migration matching the explicit tag');
    }

    const item = pending[0];
    if (required('SISUKAS_TEST_REVIEWED_SQL_SHA256') !== item.sha256) {
      fail('SQL checksum differs from independently reviewed migration');
    }
    if (!/^[0-9a-f]{64}$/.test(required('SISUKAS_TEST_BACKUP_SHA256'))) {
      fail('Require a recorded SHA-256 for a verified private Test backup');
    }
    if (required('SISUKAS_TEST_MIGRATION_APPROVAL') !== `APPLY_TEST_${item.tag}`) {
      fail('Explicit per-migration Test approval required');
    }

    console.log(`APPLYING Test migration ${item.tag}; no Production access`);
    // Drizzle performs SQL execution and journal bookkeeping. A failure may
    // occur after partial effects; never blindly rerun on errors.
    await migrate(drizzle(pool), { migrationsFolder: folder });

    const { rows: after } = await pool.query(`SELECT hash, created_at::text AS stamp
      FROM drizzle.__drizzle_migrations ORDER BY created_at, id`);
    const remaining = plan(history, after);
    if (remaining.length) {
      fail('Migration returned without recording every expected journal marker');
    }
    console.log(`PASS: Test journal advanced by ${item.tag}. Run application-specific SQL and API smoke tests.`);
  } finally {
    await pool.end();
  }
}

module.exports = { plan };

if (require.main === module) {
  main().catch(error => {
    console.error(error.message);
    process.exitCode = 2;
  });
}
