/** Validate the immutable #197 baseline as a prefix of append-only Drizzle history. */
'use strict';

const fs = require('node:fs');
const path = require('node:path');
const crypto = require('node:crypto');

const canonical = path.resolve(__dirname, '../../drizzle/migrations');

function sha(bytes) {
  return crypto.createHash('sha256').update(bytes).digest('hex');
}

function loadHistory(folder = canonical) {
  const journal = JSON.parse(fs.readFileSync(path.join(folder, 'meta/_journal.json'), 'utf8'));
  const manifest = JSON.parse(fs.readFileSync(path.join(folder, 'baseline-manifest.json'), 'utf8'));

  // Only 0000 and 0001 are permanently pinned by the recovery manifest.
  // Additional reviewed migrations are allowed, but must extend that prefix.
  if (
    journal.version !== '7' || journal.dialect !== 'postgresql' ||
    !Array.isArray(journal.entries) || !Array.isArray(manifest.migrations) ||
    manifest.migrations.length !== 2 || journal.entries.length < 2
  ) {
    throw Error('Expected Drizzle 0.x PostgreSQL history with the two pinned #197 migrations');
  }

  const seen = new Set();
  let previousWhen = 0;
  let previousSnapshotId;

  const entries = journal.entries.map((entry, idx) => {
    // Drizzle's migrator uses timestamps as a watermark. Reordered or duplicate
    // entries could result in skipped SQL even when all files are present.
    if (
      entry.idx !== idx || entry.version !== '7' || entry.breakpoints !== true ||
      !Number.isSafeInteger(entry.when) || entry.when <= previousWhen ||
      !/^[0-9]{4}_[a-zA-Z0-9_-]+$/.test(entry.tag) || seen.has(entry.tag)
    ) {
      throw Error(`Invalid migration order, metadata or duplicate at entry ${idx}`);
    }

    previousWhen = entry.when;
    seen.add(entry.tag);

    const sqlFile = path.join(folder, `${entry.tag}.sql`);
    const content = fs.readFileSync(sqlFile);
    if (!content.length || !content.toString('utf8').trim()) {
      throw Error(`Empty migration: ${entry.tag}`);
    }

    const snapshotFile = path.join(folder, 'meta', `${String(idx).padStart(4, '0')}_snapshot.json`);
    // Custom SQL migrations need not create a schema snapshot; generated ones
    // do. Validate snapshot parentage whenever a snapshot is present.
    if (fs.existsSync(snapshotFile)) {
      const snap = JSON.parse(fs.readFileSync(snapshotFile, 'utf8'));
      if (
        snap.version !== '7' || snap.dialect !== 'postgresql' || !snap.id ||
        (previousSnapshotId && snap.prevId !== previousSnapshotId)
      ) {
        throw Error(`Invalid Drizzle snapshot lineage at ${entry.tag}`);
      }
      previousSnapshotId = snap.id;
    } else if (idx < 2) {
      throw Error(`Missing pinned baseline snapshot: ${entry.tag}`);
    }

    // The pinned baseline clears session search_path. Unqualified generated
    // DDL in later migrations must run against the public schema explicitly.
    if (
      idx >= 2 &&
      !/^SET search_path TO public;\r?\n--> statement-breakpoint\r?\n/.test(content.toString('utf8'))
    ) {
      throw Error(`Missing public search_path preamble in appended migration: ${entry.tag}`);
    }

    const hash = sha(content);
    if (idx < 2) {
      const fixed = manifest.migrations[idx];
      if (entry.tag !== fixed.tag || entry.when !== fixed.when || hash !== fixed.sha256) {
        throw Error(`Immutable #197 migration changed: ${entry.tag}`);
      }
    }

    return { idx, tag: entry.tag, when: entry.when, sha256: hash, file: sqlFile };
  });

  return entries;
}

module.exports = { loadHistory };
