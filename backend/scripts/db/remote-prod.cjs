#!/usr/bin/env node
/** #238 operator-controlled Production migrations. No CI or automatic deploy entry point. */
'use strict';
const fs = require('node:fs');
const path = require('node:path');
const { URL } = require('node:url');
const { loadHistory } = require('./migration_history.cjs');
const { planProduction } = require('./production_history.cjs');
const { loadRemoteEnv } = require('./load_remote_env.cjs');

const mode = process.argv[2];
const tag = process.argv[3];
const folder = path.resolve(__dirname, '../../drizzle/migrations');
function fail(reason) { throw Error(`REFUSED (Production migration): ${reason}`); }
function required(name) {
  if (!process.env[name]) fail(`${name} is required`);
  return process.env[name];
}
function assertTarget(url) {
  let u;
  try { u = new URL(url); } catch { fail('Invalid Production URL'); }
  const ref = required('SISUKAS_EXPECTED_PROD_PROJECT_REF');
  if (!['postgres:', 'postgresql:'].includes(u.protocol) ||
      !/^[a-z0-9]{12,32}$/.test(ref) ||
      !/^[a-z0-9.-]+$/.test(u.hostname) ||
      ['localhost','127.0.0.1','::1','[::1]'].includes(u.hostname) ||
      u.hostname !== required('SISUKAS_EXPECTED_PROD_HOST') ||
      !(u.hostname.includes(ref) || decodeURIComponent(u.username).includes(ref)) ||
      u.pathname !== '/postgres' || (u.port && u.port !== '5432')) {
    fail('Production URL, host and project ref must match the independently verified target');
  }
  if (process.env.SISUKAS_DB_TLS_INSECURE !== undefined ||
      u.searchParams.get('sslmode')?.toLowerCase() === 'disable' ||
      ['sslrootcert','sslkey','sslcert'].some(x => u.searchParams.has(x))) {
    fail('TLS bypass or URL-supplied certificate options prohibited');
  }
  const expectedServer = required('SISUKAS_EXPECTED_PROD_SERVER');
  if (!expectedServer || expectedServer.includes('/')) fail('Server identity must be a bare address');
  u.searchParams.delete('sslmode');
  return u;
}
async function main() {
  if (!['plan','verify','apply'].includes(mode) ||
      (mode !== 'apply' && (tag || process.argv.length !== 3)) ||
      (mode === 'apply' && (!tag || process.argv.length !== 4))) {
    fail('Usage: remote-prod.cjs plan|verify|apply <one-reviewed-tag>');
  }
  loadRemoteEnv('prod');

  const history = loadHistory(folder);
  const url = assertTarget(required('PROD_DATABASE_URL'));
  // Credentials and connection must be pinned to Production independently of schema checks.
  const { Pool } = require('pg');
  const { drizzle } = require('drizzle-orm/node-postgres');
  const { migrate } = require('drizzle-orm/node-postgres/migrator');
  const pool = new Pool({
    connectionString: url.toString(),
    ssl: { ca: fs.readFileSync(required('SISUKAS_DB_TLS_CA_FILE'), 'utf8'), rejectUnauthorized: true },
    max: 1, connectionTimeoutMillis: 10000, idleTimeoutMillis: 5000,
  });
  try {
    const client = await pool.connect();
    try {
      const { rows: [identity] } = await client.query(`SELECT current_database() AS database,
        current_user AS role, host(inet_server_addr()) AS server,
        inet_server_port() AS port, current_setting('server_version_num')::int AS version`);
      if (identity.database !== 'postgres' || identity.role !== 'postgres' ||
          identity.server !== required('SISUKAS_EXPECTED_PROD_SERVER') ||
          identity.port !== 5432 || identity.version < 170000 || identity.version >= 180000) {
        fail('Live server identity does not match independently verified Production target');
      }
      const { rows: [presence] } = await client.query(
        "SELECT to_regclass('drizzle.__drizzle_migrations') IS NOT NULL AS journal");
      if (!presence.journal) fail('Production migration journal missing');
      const readJournal = async () => (await client.query(`SELECT id, hash, created_at::text AS stamp
        FROM drizzle.__drizzle_migrations ORDER BY created_at, id`)).rows;
      const before = await readJournal();
      const pending = planProduction(history, before);
      console.log(`Production project ${required('SISUKAS_EXPECTED_PROD_PROJECT_REF')}; recorded ${before.length}; pending ${pending.length}`);
      for (const entry of pending) console.log(`PENDING ${entry.tag} created_at=${entry.when} sha256=${entry.sha256}`);
      if (mode === 'plan') { console.log('READ-ONLY PLAN: no migration applied'); return; }
      if (mode === 'verify') {
        if (pending.length) fail('Pending Production migrations remain');
        console.log('PASS: Production journal matches reviewed canonical history and legacy marker');
        return;
      }
      if (pending.length !== 1 || pending[0].tag !== tag) {
        fail('Apply requires exactly one pending migration with matching explicit tag');
      }
      const entry = pending[0];
      if (required('SISUKAS_PROD_REVIEWED_SQL_SHA256') !== entry.sha256 ||
          !/^[0-9a-f]{64}$/.test(required('SISUKAS_PROD_BACKUP_SHA256')) ||
          required('SISUKAS_PROD_MIGRATION_APPROVAL') !== `APPLY_PRODUCTION_${entry.tag}`) {
        fail('Reviewed SQL checksum, backup fingerprint and per-migration approval required');
      }
      // #218: reject malformed / duplicated identities before running the index DDL.
      if (entry.tag === '0001_provider_identity') {
        const { rows: [index] } = await client.query(`SELECT to_regclass('public.account_provider_identity_unique') IS NOT NULL AS present`);
        if (index.present) fail('Provider identity index already present but journal missing; investigate');
        const { rows: [dup] } = await client.query(`SELECT EXISTS (
          SELECT 1 FROM public.account GROUP BY provider_id, account_id HAVING count(*) > 1
        ) AS present`);
        if (dup.present) fail('Duplicate provider identity exists');
      }
      console.log(`APPLYING reviewed Production migration ${entry.tag}`);
      // Drizzle controls actual migration SQL and journal updates. On error,
      // always inspect the live journal; do not blindly retry after partial effects.
      await migrate(drizzle(client), { migrationsFolder: folder });
      const after = await readJournal();
      const remaining = planProduction(history, after);
      if (remaining.length || after.length !== before.length + 1 ||
          after.at(-1).hash !== entry.sha256 || after.at(-1).stamp !== String(entry.when)) {
        fail('Post-migration journal does not contain exactly one newly applied reviewed migration');
      }
      console.log(`PASS: Production migration ${entry.tag} recorded. Run independent postflight and service checks.`);
    } finally { client.release(); }
  } finally { await pool.end(); }
}
module.exports = { assertTarget };
if (require.main === module) main().catch(e => { console.error(e.message); process.exitCode = 2; });
