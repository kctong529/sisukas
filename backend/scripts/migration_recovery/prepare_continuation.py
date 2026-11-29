#!/usr/bin/env python3
"""Prepare disposable-only Drizzle 0.x continuation files. Never contacts databases.

The generated baseline adoption rows are synthetic *adoption markers* for a disposable
proof of concept, not evidence that the baseline SQL was executed historically.
"""
import argparse
import hashlib
import json
import re
from pathlib import Path

EXPECTED_BASELINE = 'e59ea1405d61d5b2c6d99f399fbf4d0cd2bd885737fc67618a60b32dfa8eee63'
EXPECTED_0006 = 'd5b8443ecac05835d1a0e210f09b4d56302c86569d44d8636760f70ffa40712a'
BASE = 1800000000000
INDEX = BASE + 1000
PROBE = BASE + 2000
INDEX_NAME = 'account_provider_identity_unique'
PROBE_NAME = 'sisukas_197_migration_probe'


def digest(text):
    return hashlib.sha256(text.encode()).hexdigest()


def prepare(reference: Path, migration: Path, out: Path):
    baseline_bytes = reference.read_bytes()
    migration_bytes = migration.read_bytes()
    if hashlib.sha256(baseline_bytes).hexdigest() != EXPECTED_BASELINE:
        raise ValueError('Pinned baseline checksum changed')
    if hashlib.sha256(migration_bytes).hexdigest() != EXPECTED_0006:
        raise ValueError('Standalone 0006 checksum changed')
    baseline = baseline_bytes.decode()
    index_sql = migration_bytes.decode()
    # The standalone SQL controls its own transaction. Drizzle owns the
    # transaction when the *same DDL* is included in its migration chain.
    index_sql = re.sub(r'(?m)^BEGIN;\s*$', '', index_sql)
    index_sql = re.sub(r'(?m)^COMMIT;\s*$', '', index_sql)
    for token in ('-- CANDIDATE ONLY: #197.', 'CREATE SCHEMA public;', 'CREATE TABLE public.account (', 'CREATE TABLE public.course_snapshots ('):
        if token not in baseline:
            raise ValueError(f'Invalid pre-0006 baseline: missing {token}')
    if f'CREATE UNIQUE INDEX {INDEX_NAME}' in baseline:
        raise ValueError('Pre-0006 reference already contains 0006 index')
    if f'CREATE UNIQUE INDEX {INDEX_NAME}' not in index_sql:
        raise ValueError('0006 migration missing expected index')
    if PROBE_NAME in baseline or PROBE_NAME in index_sql:
        raise ValueError('Probe collision')
    if out.exists() and any(out.iterdir()):
        raise ValueError('Output directory must be empty')
    out.mkdir(parents=True, exist_ok=True)
    (out / 'meta').mkdir()
    # Use an isolated, *new* journal, not the recovered historical one.
    tags = ('0000_sisukas_197_baseline', '0001_sisukas_197_provider_identity', '0002_sisukas_197_probe')
    payloads = (baseline, index_sql, f'CREATE TABLE public.{PROBE_NAME} (id integer PRIMARY KEY);\n')
    timestamps = (BASE, INDEX, PROBE)
    for tag, payload in zip(tags, payloads):
        (out / f'{tag}.sql').write_text(payload)
    journal = {'version': '7', 'dialect': 'postgresql', 'entries': [
        {'idx': i, 'version': '7', 'when': when, 'tag': tag, 'breakpoints': True}
        for i, (tag, when) in enumerate(zip(tags, timestamps))
    ]}
    (out / 'meta' / '_journal.json').write_text(json.dumps(journal, indent=2) + '\n')
    manifest = {'timestamps': dict(zip(['baseline', 'provider_index', 'probe'], timestamps)),
                'sha256': dict(zip(['baseline', 'provider_index', 'probe'], map(digest, payloads))),
                'note': 'Disposable-only adoption markers: not historical migration evidence'}
    (out / 'fixture-manifest.json').write_text(json.dumps(manifest, indent=2) + '\n')
    return manifest


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--reference', type=Path, required=True)
    parser.add_argument('--migration-0006', type=Path, required=True)
    parser.add_argument('--output', type=Path, required=True)
    args = parser.parse_args()
    print(json.dumps(prepare(args.reference, args.migration_0006, args.output), indent=2))


if __name__ == '__main__':
    main()
