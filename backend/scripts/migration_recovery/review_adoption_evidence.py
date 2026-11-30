#!/usr/bin/env python3
"""Offline #197 operator evidence gate. NEVER opens a database or writes journal SQL.

Checks previously exported read-only schema/journal evidence and a local scoped
pg_dump archive. This is a review gate, NOT authorization for live adoption.
"""
import argparse
import hashlib
import json
from pathlib import Path
import re
import subprocess
import sys
from datetime import datetime, timezone

from plan_adoption import build_plan

SCHEMA_TOC = re.compile(r'^\d+;.* SCHEMA - (\S+) ')
TABLE_DATA_TOC = re.compile(r'^\d+;.* TABLE DATA (public|drizzle) (\S+) ')
EXPECTED_PUBLIC_TABLES = frozenset({
    'account', 'calendar_hidden_groups', 'calendar_occurrence_overrides',
    'course_grades', 'course_snapshots', 'favourites', 'feedback',
    'plan_instances', 'plans', 'session', 'user', 'verification',
})


def inspect_archive(path, state, max_age_hours=24, now=None):
    path = path.resolve(strict=True)
    if not path.is_file() or path.stat().st_size == 0:
        raise ValueError('Backup archive is empty or not a regular file')
    if path.stat().st_mode & 0o077:
        raise ValueError('Backup archive is accessible to group/others; chmod 600 before reviewing')
    now = datetime.now(timezone.utc).timestamp() if now is None else now
    age = now - path.stat().st_mtime
    if age < -300 or age > max_age_hours * 3600:
        raise ValueError('Backup is stale or has a future modification time; take a new scoped backup')
    try:
        proc = subprocess.run(
            ['pg_restore', '--list', str(path)], text=True, capture_output=True,
            check=True, timeout=30,
        )
    except (OSError, subprocess.SubprocessError) as exc:
        raise ValueError('Cannot validate backup TOC with pg_restore') from exc
    contents = proc.stdout
    if 'Format: CUSTOM' not in contents:
        raise ValueError('Expected PostgreSQL custom-format archive')
    if 'Dumped from database version: 17.' not in contents:
        raise ValueError('Expected PostgreSQL 17 source archive')
    schemas = {m.group(1) for line in contents.splitlines() if (m := SCHEMA_TOC.match(line))}
    expected_schemas = {'public', 'drizzle'} if state == 'production_pre0006' else {'public'}
    if schemas != expected_schemas:
        raise ValueError(f'Unexpected archive schema declarations: {sorted(schemas)}')
    public_data = {m.group(2) for line in contents.splitlines() if (m := TABLE_DATA_TOC.match(line)) and m.group(1) == 'public'}
    if public_data != EXPECTED_PUBLIC_TABLES:
        raise ValueError(f'Unexpected public table-data archive contents: {sorted(public_data)}')
    drizzle_data = {m.group(2) for line in contents.splitlines() if (m := TABLE_DATA_TOC.match(line)) and m.group(1) == 'drizzle'}
    if drizzle_data != ({'__drizzle_migrations'} if state == 'production_pre0006' else set()):
        raise ValueError('Historical migration journal archive scope differs')
    # Stream hashing: backup archives may be large and contain private data.
    digest = hashlib.sha256()
    with path.open('rb') as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b''):
            digest.update(chunk)
    # Deliberately do not dump TOC to stdout (may disclose internal metadata).
    return {'size_bytes': path.stat().st_size, 'sha256': digest.hexdigest(),
            'age_hours': round(age / 3600, 2), 'public_table_data_count': len(public_data),
            'contains_historical_journal': bool(drizzle_data)}


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--target', required=True, choices=['test', 'production'])
    parser.add_argument('--archive', type=Path, required=True)
    parser.add_argument('--test-schema', type=Path, required=True)
    parser.add_argument('--production-schema', type=Path, required=True)
    parser.add_argument('--test-inventory', type=Path, required=True)
    parser.add_argument('--production-inventory', type=Path, required=True)
    parser.add_argument('--migration-0006', type=Path, required=True)
    parser.add_argument('--max-backup-age-hours', type=float, default=24)
    args = parser.parse_args(argv)
    try:
        if not (0 < args.max_backup_age_hours <= 168):
            raise ValueError('Backup max age must be 0–168 hours')
        plan = build_plan(args.test_schema.read_text(), args.production_schema.read_text(),
                          args.test_inventory.read_text(), args.production_inventory.read_text(),
                          args.migration_0006)
        state = 'test_post0006' if args.target == 'test' else 'production_pre0006'
        expected = {'schema': 'post_0006', 'journal': 'journal_absent'} if args.target == 'test' else \
                   {'schema': 'pre_0006', 'journal': 'historical_0000_only'}
        if plan[args.target] != expected:
            raise ValueError('Evidence does not match expected target state')
        archive = inspect_archive(args.archive, state, args.max_backup_age_hours)
        report = {'issue': 197, 'target': args.target, 'classification': state,
                  'mode': 'offline_review_only', 'evidence': archive,
                  'shared_database_writes_authorized': False,
                  'production_provider_identity_authorized': False,
                  'next_action': 'Manually verify target identity and re-run fresh read-only live preflights'}
        print(json.dumps(report, indent=2))
    except (OSError, ValueError) as exc:
        print(f'FAIL: {exc}', file=sys.stderr)
        return 2
    return 0


if __name__ == '__main__':
    sys.exit(main())
