/* #197 disposable-only: exercise real drizzle-orm/node-postgres migrator. */
const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const { Pool } = require('pg');
const { drizzle } = require('drizzle-orm/node-postgres');
const { migrate } = require('drizzle-orm/node-postgres/migrator');

async function main() {
  const scenario = process.argv[2];
  if (!['fresh', 'production', 'test'].includes(scenario)) throw Error('Invalid scenario');
  const folder = process.argv[3];
  if (!folder || !path.isAbsolute(folder)) throw Error('Migrations folder must be an absolute path');
  const manifest = JSON.parse(fs.readFileSync(path.join(folder, 'fixture-manifest.json'), 'utf8'));
  const ts = manifest.timestamps;
  const sqlFiles = fs.readdirSync(folder).filter(n => /^000[012]_.*\.sql$/.test(n));
  assert.equal(sqlFiles.length, 3);
  const pool = new Pool({ host: '127.0.0.1', port: 5432, database: 'postgres', user: 'postgres', password: 'disposable-only' });
  const db = drizzle(pool);
  try {
    async function q(s, params = []) { return (await pool.query(s, params)).rows; }
    async function recorded() {
      return q('SELECT hash, created_at::text AS created_at FROM drizzle.__drizzle_migrations ORDER BY created_at, id');
    }
    async function assertState(expected) {
      const rows = await recorded();
      assert.deepEqual(rows.map(x => Number(x.created_at)), expected, 'Unexpected journal high-water mark');
      const hashes = {
        [ts.baseline]: manifest.sha256.baseline,
        [ts.provider_index]: manifest.sha256.provider_index,
        [ts.probe]: manifest.sha256.probe,
      };
      for (const row of rows) {
        const stamp = Number(row.created_at);
        if (stamp === ts.baseline || stamp === ts.provider_index || stamp === ts.probe)
          assert.equal(row.hash, hashes[stamp], `Unexpected adopted migration hash at ${stamp}`);
      }
      assert.equal((await q("SELECT to_regclass('public.sisukas_197_migration_probe') IS NOT NULL AS installed"))[0].installed, true);
      assert.equal((await q("SELECT to_regclass('public.account_provider_identity_unique') IS NOT NULL AS installed"))[0].installed, true);
      assert.equal((await q("SELECT count(*)::int AS n FROM pg_policies WHERE schemaname='public'"))[0].n, 41);
    }
    const expected = scenario === 'fresh' ? [ts.baseline, ts.provider_index, ts.probe]
      : scenario === 'production' ? [1769645984749, ts.baseline, ts.provider_index, ts.probe]
      : [ts.baseline, ts.provider_index, ts.probe];
    // Deliberately run the *real* migrator twice and inspect results each time.
    for (let pass = 1; pass <= 2; pass++) {
      await migrate(db, { migrationsFolder: folder });
      await assertState(expected);
      process.stdout.write(`PASS: ${scenario}, Drizzle pass ${pass}, journal ${expected.join(',')}\n`);
    }
  } finally { await pool.end(); }
}
main().catch(e => { console.error(e); process.exitCode = 1; });
