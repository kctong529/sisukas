#!/usr/bin/env python3
"""#197: Offline, read-only comparison of schema-only pg_dump exports.

This is a preflight aid, NOT a Drizzle migration/adoption command.
Inputs are separately verified Test and Production PUBLIC SCHEMA dumps made with
pg_dump --schema-only --schema=public --no-owner --no-privileges.
"""

import argparse
import difflib
import os
import re
import sys
from pathlib import Path

EXPECTED_INDEX = (
    'CREATE UNIQUE INDEX account_provider_identity_unique '
    'ON public.account USING btree (provider_id, account_id);'
)
RESTRICT_LINE = re.compile(r'^\\(?:un)?restrict(?:\s+.*)?$')
INDEX_COMMENT = (
    '--\n'
    '-- Name: account_provider_identity_unique; Type: INDEX; Schema: public; Owner: -\n'
    '--\n\n'
)


def clean_dump(raw: str) -> str:
    """Remove only non-schema pg_dump session guards; preserve SQL otherwise."""
    return '\n'.join(
        line for line in raw.splitlines()
        if not RESTRICT_LINE.fullmatch(line.strip())
    ).rstrip() + '\n'


def remove_expected_index(test_dump: str) -> str:
    """Strip precisely the known #218-only index (once), not arbitrary DDL."""
    if test_dump.count(EXPECTED_INDEX) != 1:
        raise ValueError('Test schema must contain exactly one expected 0006 index definition')
    if test_dump.count(INDEX_COMMENT) != 1:
        raise ValueError('Test schema must contain exactly one expected 0006 index comment')
    return test_dump.replace('\n' + INDEX_COMMENT + EXPECTED_INDEX + '\n\n', '', 1)


def compare(test_raw: str, production_raw: str) -> tuple[bool, str, str]:
    test_clean = clean_dump(test_raw)
    production_clean = clean_dump(production_raw)
    try:
        test_pre_0006 = remove_expected_index(test_clean)
    except ValueError as exc:
        return False, str(exc), production_clean
    if EXPECTED_INDEX in production_clean:
        return False, 'Production already contains 0006; stop and revise baseline strategy', production_clean
    if test_pre_0006 != production_clean:
        diff = '\n'.join(difflib.unified_diff(
            production_clean.splitlines(), test_pre_0006.splitlines(),
            fromfile='Production', tofile='Test minus 0006', lineterm=''
        ))
        return False, 'Unexpected schema drift detected:\n' + diff, production_clean
    return True, 'Schemas match except for the expected 0006 provider identity index', production_clean


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--test', type=Path, required=True, help='Test public-schema-only pg_dump')
    parser.add_argument('--production', type=Path, required=True, help='Production public-schema-only pg_dump')
    parser.add_argument('--candidate', type=Path, help='Write Production baseline SQL candidate after validation (offline)')
    args = parser.parse_args()

    test_raw = args.test.read_text(encoding='utf-8')
    prod_raw = args.production.read_text(encoding='utf-8')
    for name, raw in [('Test', test_raw), ('Production', prod_raw)]:
        if re.search(r'(?im)^COPY\s+.+\s+FROM\s+stdin', raw):
            parser.error(f'{name} dump appears to contain table data; schema-only dumps required')
        if '-- PostgreSQL database dump' not in raw or '-- PostgreSQL database dump complete' not in raw:
            parser.error(f'{name} input does not look like a complete pg_dump output')
        if 'CREATE TABLE' not in raw:
            parser.error(f'{name} dump has no CREATE TABLE statements')

    ok, detail, candidate = compare(test_raw, prod_raw)
    print(('PASS: ' if ok else 'FAIL: ') + detail)
    if not ok:
        return 1
    if args.candidate:
        if args.candidate.exists():
            parser.error('Candidate file already exists; refusing to overwrite it')
        args.candidate.parent.mkdir(parents=True, exist_ok=True)
        fd = os.open(args.candidate, os.O_CREAT | os.O_EXCL | os.O_WRONLY, 0o600)
        with os.fdopen(fd, 'w', encoding='utf-8') as out:
            out.write('-- CANDIDATE ONLY: #197. Not ready for shared databases.\n')
            out.write('-- Generated from Production public schema, pre-0006.\n')
            out.write('-- Review roles, extensions, grants, RLS and Drizzle journal strategy.\n\n')
            out.write(candidate)
        print(f'Wrote offline candidate to {args.candidate}')
    return 0


if __name__ == '__main__':
    sys.exit(main())
