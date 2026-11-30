#!/usr/bin/env node
/** Apply canonical Drizzle migrations only to the Compose-managed PG17 dev database. */
'use strict';

const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { Client } = require('pg');

const backend = path.resolve(__dirname, '../..');
const root = path.resolve(backend, '..');
const compose = path.join(root, 'docker-compose.yml');
const service = 'postgres-dev';
const expected = {
  host: '127.0.0.1', port: 55432,
  database: 'sisukas_local', user: 'sisukas_local_user', password: 'local_dev_only',
};

function fail(message) {
  console.error(`REFUSED (local migrations): ${message}`);
  process.exitCode = 2;
}

function docker(args) {
  const result = spawnSync('docker', ['compose', '-f', compose, '--profile', 'local', ...args],
    { cwd: root, encoding: 'utf8' });
  if (result.error || result.status !== 0) {
    throw new Error(result.error?.message || result.stderr?.trim() || 'docker compose failed');
  }
  return result.stdout.trim();
}

async function main() {
  // Require the live Compose service and its exact, loopback-only published port.
  const container = docker(['ps', '-q', service]);
  if (!container) throw new Error('Start the database first: docker compose --profile local up -d postgres-dev');
  const mapping = docker(['port', service, '5432']);
  if (mapping !== '127.0.0.1:55432') throw new Error(`Unexpected Compose port mapping: ${mapping}`);
  // Compare the container system identifier with the independently opened
  // client connection, preventing an accidental migration through a port tunnel.
  const serviceIdentity = docker(['exec', '-T', service, 'psql', '-X', '-At', '-v', 'ON_ERROR_STOP=1',
    '-U', expected.user, '-d', expected.database, '-c',
    'SELECT system_identifier FROM pg_control_system()']);
  if (!/^\d+$/.test(serviceIdentity)) throw new Error('Could not establish Compose PostgreSQL identity');
  const client = new Client({ ...expected, ssl: false, connectionTimeoutMillis: 3000 });
  await client.connect();
  try {
    const { rows } = await client.query(`
      SELECT current_database() AS database, current_user AS role,
             (SELECT system_identifier::text FROM pg_control_system()) AS system_identifier,
             current_setting('server_version_num')::integer AS version
    `);
    const actual = rows[0];
    if (actual.database !== expected.database || actual.role !== expected.user ||
        actual.system_identifier !== serviceIdentity || actual.version < 170000 || actual.version >= 180000)
      throw new Error('Connection does not match the Compose-managed PostgreSQL 17 development database');

    // Existing tables without a journal cannot be safely treated as fresh.
    const state = await client.query(`
      SELECT to_regclass('drizzle.__drizzle_migrations') IS NOT NULL AS journal,
             (SELECT count(*)::integer FROM pg_tables
               WHERE schemaname = 'public' AND tablename <> '__drizzle_migrations') AS tables
    `);
    if (state.rows[0].tables > 0 && !state.rows[0].journal)
      throw new Error('Application tables exist without a Drizzle journal; refusing to adopt an unknown database');
  } finally {
    await client.end();
  }

  // Existing guarded migrator remains the only SQL execution path. Explicitly
  // override all database connection variables (including inherited .env values).
  const env = { ...process.env };
  for (const key of ['DATABASE_URL', 'DIRECT_URL', 'SUPABASE_DB_URL', 'PGHOST',
                     'PGPORT', 'PGUSER', 'PGPASSWORD', 'PGDATABASE', 'PGSERVICE']) delete env[key];
  env.SISUKAS_DISPOSABLE_DB = '1';
  env.DATABASE_URL = `postgresql://${expected.user}:${expected.password}@127.0.0.1:${expected.port}/${expected.database}?sslmode=disable`;
  env.PGSSLMODE = 'disable';
  const result = spawnSync(process.execPath,
    [path.join(backend, 'scripts/db/guard_db.cjs'), 'migrate'],
    { cwd: backend, env, stdio: 'inherit' });
  if (result.error || result.status !== 0) throw new Error(result.error?.message || 'Drizzle migration failed');
  console.log('PASS: canonical migrations applied to Compose-managed local PostgreSQL 17');
}

main().catch(error => fail(error.message));
