#!/usr/bin/env node
/** Exercise a real backend route against a uniquely seeded local PG17 row. */
'use strict';

const { spawnSync } = require('node:child_process');
const path = require('node:path');
const { randomUUID } = require('node:crypto');
const { Client } = require('pg');

const backend = path.resolve(__dirname, '../..');
const root = path.resolve(backend, '..');
const compose = path.join(root, 'docker-compose.yml');
const connection = {
  host: '127.0.0.1', port: 55432, database: 'sisukas_local',
  user: 'sisukas_local_user', password: 'local_dev_only', ssl: false,
  connectionTimeoutMillis: 3000,
};
const baseUrl = process.env.SISUKAS_LOCAL_BACKEND_URL ?? 'http://127.0.0.1:3000';
const target = new URL(baseUrl);
if (target.protocol !== 'http:' || !['localhost', '127.0.0.1', '[::1]'].includes(target.hostname) ||
    target.username || target.password || target.pathname !== '/' || target.search || target.hash) {
  console.error('REFUSED: smoke test requires a loopback HTTP backend URL');
  process.exit(2);
}

function docker(args) {
  const run = spawnSync('docker', ['compose', '-f', compose, '--profile', 'local', ...args],
    { cwd: root, encoding: 'utf8' });
  if (run.error || run.status !== 0) throw new Error(run.error?.message || run.stderr?.trim() || 'docker compose failed');
  return run.stdout.trim();
}

async function main() {
  const container = docker(['ps', '-q', 'postgres-dev']);
  if (!container) throw new Error('Local PostgreSQL is not running');
  if (docker(['port', 'postgres-dev', '5432']) !== '127.0.0.1:55432')
    throw new Error('Unexpected local PostgreSQL port mapping');
  const id = docker(['exec', '-T', 'postgres-dev', 'psql', '-X', '-At', '-v', 'ON_ERROR_STOP=1',
    '-U', connection.user, '-d', connection.database, '-c',
    'SELECT system_identifier FROM pg_control_system()']);
  if (!/^\d+$/.test(id)) throw new Error('Cannot identify Compose PostgreSQL');

  const client = new Client(connection);
  await client.connect();
  // The uniquely named record is the only data the smoke test may delete.
  const code = `CS-SMOKE-${randomUUID().replace(/-/g, '').slice(0, 20).toUpperCase()}`;
  try {
    const check = (await client.query(`SELECT current_database() AS database, current_user AS role,
      (SELECT system_identifier::text FROM pg_control_system()) AS system_identifier,
      current_setting('server_version_num')::integer AS version`)).rows[0];
    if (check.database !== connection.database || check.role !== connection.user ||
        check.system_identifier !== id || check.version < 170000 || check.version >= 180000)
      throw new Error('Database identity differs from local Compose PostgreSQL 17');
    const journal = (await client.query(`SELECT created_at FROM drizzle.__drizzle_migrations ORDER BY created_at`)).rows;
    if (journal.length !== 2 || String(journal[0].created_at) !== '1795000000000' ||
        String(journal[1].created_at) !== '1795000001000')
      throw new Error('Canonical migration journal is missing or unexpected');

    await client.query(`INSERT INTO public.course_snapshots
      (course_code, course_id, payload, snapshot_hash, expires_at)
      VALUES ($1, $2, $3::jsonb, $4, NOW() + INTERVAL '5 minutes')`,
      [code, 'smoke-local', JSON.stringify({ smoke: true }), '0'.repeat(64)]);
    const health = await fetch(new URL('/health', target), { signal: AbortSignal.timeout(5000) });
    const healthData = await health.json();
    if (!health.ok || healthData.checks?.find(c => c.name === 'database')?.status !== 'ok')
      throw new Error('Backend health/database check failed');
    const url = new URL('/api/course-snapshots/status', target);
    url.searchParams.set('courseCode', code);
    const response = await fetch(url, { signal: AbortSignal.timeout(5000) });
    const data = await response.json();
    if (!response.ok || data.courseCode !== code || data.hasAny !== true ||
        data.hasLive !== true || Number(data.totalCount) !== 1 || Number(data.liveCount) !== 1)
      throw new Error(`Backend did not read the seeded local row: ${JSON.stringify(data)}`);
    console.log('PASS: backend health and course-snapshot API read seeded local PG17 data');
  } finally {
    // Keep cleanup scoped to the row created by this invocation.
    try { await client.query('DELETE FROM public.course_snapshots WHERE course_code = $1 AND course_id = $2', [code, 'smoke-local']); }
    finally { await client.end(); }
  }
}

main().catch(error => {
  console.error(`FAIL: local backend smoke: ${error.message}`);
  process.exitCode = 1;
});
