/* #197: actual Drizzle migrator, disposable PostgreSQL only. */
const assert = require('node:assert/strict');
const fs = require('node:fs');
const crypto = require('node:crypto');
const path = require('node:path');
const { Pool } = require('pg');
const { drizzle } = require('drizzle-orm/node-postgres');
const { migrate } = require('drizzle-orm/node-postgres/migrator');
const scenario = process.argv[2];
const folder = process.argv[3];
if (!['fresh','production','test'].includes(scenario) || !folder || !path.isAbsolute(folder))
  throw Error('Disposable scenario and absolute canonical migrations directory required');
const manifest = JSON.parse(fs.readFileSync(path.join(folder, 'baseline-manifest.json'),'utf8'));
const migrations = manifest.migrations;
const journal = JSON.parse(fs.readFileSync(path.join(folder,'meta','_journal.json'),'utf8'));
assert.equal(migrations.length,2);
assert.deepEqual(journal.entries.map(x=>x.when), migrations.map(x=>x.when));
assert.ok(migrations[1].when < Date.now(), 'Canonical journal must not be future-dated');
for (const m of migrations) {
  const actual = crypto.createHash('sha256').update(fs.readFileSync(path.join(folder,m.tag+'.sql'))).digest('hex');
  assert.equal(actual,m.sha256,'Canonical migration SQL altered');
}
const historical = 1769645984749;
const expected = scenario === 'production' ? [historical,...migrations.map(x=>x.when)] : migrations.map(x=>x.when);
const pool = new Pool({host:'127.0.0.1',port:5432,database:'postgres',user:'postgres',password:'disposable-only'});
async function rows(sql) {return (await pool.query(sql)).rows;}
async function checkJournal() {
  const exists = (await rows("SELECT to_regclass('drizzle.__drizzle_migrations') IS NOT NULL AS yes"))[0].yes;
  if (!exists) return;
  const actual = await rows('SELECT hash,created_at::text AS stamp FROM drizzle.__drizzle_migrations ORDER BY created_at,id');
  const stamps = actual.map(x=>Number(x.stamp));
  assert.deepEqual(stamps,expected.slice(0,stamps.length),'Unexpected journal high-water mark or ordering');
  for(const entry of actual) {
    const m=migrations.find(x=>x.when===Number(entry.stamp));
    if(m) assert.equal(entry.hash,m.sha256,'Canonical migration hash mismatch');
  }
}
(async()=> {
  try {
    await checkJournal();
    await migrate(drizzle(pool), {migrationsFolder:folder});
    await checkJournal();
    const recorded=await rows('SELECT created_at::text AS stamp FROM drizzle.__drizzle_migrations ORDER BY created_at,id');
    assert.deepEqual(recorded.map(x=>Number(x.stamp)),expected,'Missing canonical journal entries');
    assert.equal((await rows("SELECT to_regclass('public.account_provider_identity_unique') IS NOT NULL AS yes"))[0].yes,true);
    assert.equal((await rows("SELECT count(*)::int AS n FROM pg_policies WHERE schemaname='public'"))[0].n,41);
    assert.equal((await rows("SELECT count(*)::int AS n FROM information_schema.tables WHERE table_schema='public' AND table_type='BASE TABLE'"))[0].n,12);
    console.log(`PASS: canonical ${scenario} Drizzle execution, journal ${expected.join(',')}`);
  } finally {await pool.end();}
})().catch(err=>{console.error(err);process.exitCode=1;});
