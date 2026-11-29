#!/usr/bin/env python3
"""#197 offline, fail-closed adoption *plan*; never writes SQL or connects to DB.

Consumes the reviewed schema-only dumps and psql inventory reports, and pins the
historic production baseline by checksum. Output is diagnostic, NOT migration SQL.
"""
import argparse
import hashlib
import json
from pathlib import Path
import sys

from compare_baseline import compare, clean_dump, EXPECTED_INDEX

HERE = Path(__file__).resolve().parent
REFERENCE = HERE / 'reference' / 'production_pre0006.sql'
EXPECTED_BASELINE_SHA256 = 'e59ea1405d61d5b2c6d99f399fbf4d0cd2bd885737fc67618a60b32dfa8eee63'
EXPECTED_0006_SHA256 = 'd5b8443ecac05835d1a0e210f09b4d56302c86569d44d8636760f70ffa40712a'
HISTORIC_HASH = 'b0a89b369ac699fb6f7f49e3c9c0ceab7b4123d94d12940d09d5495464a547ad'
HISTORIC_WHEN = '1769645984749'


def sha256(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def journal_section(inventory):
    start = inventory.find('== Drizzle journal existence ==')
    stop = inventory.find('== Relevant objects installed ==')
    if start < 0 or stop <= start:
        raise ValueError('Inventory lacks complete Drizzle journal section')
    return inventory[start:stop]


def classify(inventory, label):
    segment = journal_section(inventory)
    if label == 'test':
        if 'journal_exists' not in segment or '\nf\n' not in '\n'.join(x.strip() for x in segment.splitlines()):
            raise ValueError('Test journal must be absent')
        if '(0 rows)' not in segment or HISTORIC_HASH in segment:
            raise ValueError('Test inventory contains unexpected journal records')
        return 'journal_absent'
    if label == 'production':
        if 'journal_exists' not in segment or '\nt\n' not in '\n'.join(x.strip() for x in segment.splitlines()):
            raise ValueError('Production journal must exist')
        if segment.count(HISTORIC_HASH) != 1 or segment.count(HISTORIC_WHEN) != 1:
            raise ValueError('Production historic 0000 hash or timestamp differs')
        if '(1 row)' not in segment or '(2 rows)' in segment:
            raise ValueError('Production journal has unexpected record count')
        return 'historical_0000_only'
    raise ValueError('Unknown environment')


def build_plan(test_dump, prod_dump, test_inventory, prod_inventory, migration_0006):
    if sha256(REFERENCE) != EXPECTED_BASELINE_SHA256:
        raise ValueError('Versioned reference SHA-256 mismatch; investigate before changing it')
    if sha256(migration_0006) != EXPECTED_0006_SHA256:
        raise ValueError('0006 SQL changed; review and re-approve migration contract')
    ref = REFERENCE.read_text(encoding='utf-8')
    if not ref.startswith('-- CANDIDATE ONLY: #197.'):
        raise ValueError('Reference safety header missing')
    if EXPECTED_INDEX in ref:
        raise ValueError('Reference contains post-0006 index')
    for label, raw in [('Test', test_dump), ('Production', prod_dump)]:
        if '-- PostgreSQL database dump complete' not in raw or 'CREATE TABLE public.account (' not in raw:
            raise ValueError(f'{label} dump is not a complete schema-only pg_dump')
        if '\nCOPY ' in raw or '\nINSERT INTO ' in raw:
            raise ValueError(f'{label} dump may contain data')
    ok, detail, production_clean = compare(test_dump, prod_dump)
    if not ok:
        raise ValueError(detail)
    # The reference includes only the review-only four-line safety preamble.
    reference_body = ref.split('\n\n', 1)[1]
    if clean_dump(reference_body) != production_clean:
        raise ValueError('Production dump drifted from pinned pre-0006 reference')
    return {
        'issue': 197,
        'mode': 'offline_dry_run_only',
        'baseline_sha256': EXPECTED_BASELINE_SHA256,
        'migration_0006_sha256': EXPECTED_0006_SHA256,
        'test': {'schema': 'post_0006', 'journal': classify(test_inventory, 'test')},
        'production': {'schema': 'pre_0006', 'journal': classify(prod_inventory, 'production')},
        'safe_next_action': 'Validate actual Drizzle 0.31.x/0.45.x continuation and adoption in disposable copies',
        'journal_mutations_authorized': False,
        'production_0006_authorized': False,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for flag in ('test-schema', 'production-schema', 'test-inventory', 'production-inventory', 'migration-0006'):
        parser.add_argument('--' + flag, required=True, type=Path)
    args = parser.parse_args()
    try:
        report = build_plan(
            args.test_schema.read_text(), args.production_schema.read_text(),
            args.test_inventory.read_text(), args.production_inventory.read_text(), args.migration_0006,
        )
    except (ValueError, OSError) as exc:
        print(f'FAIL: {exc}', file=sys.stderr)
        return 1
    print(json.dumps(report, indent=2))
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
