#!/usr/bin/env python3
"""#197: build review-only v7 Drizzle snapshot pair from a generated post-0006 snapshot.

Never writes to the repository's canonical migration folder.
"""
import argparse
import copy
import json
from pathlib import Path
import shutil
import sys
import uuid

ACCOUNT_INDEX = "account_provider_identity_unique"
CANONICAL = ("0000_sisukas_baseline", "0001_provider_identity")

def prepare(source: Path, canonical: Path, output: Path) -> None:
    if output.exists():
        raise ValueError(f"Refusing existing output: {output}")
    journal = json.loads((canonical / "meta/_journal.json").read_text())
    if [x["tag"] for x in journal["entries"]] != list(CANONICAL):
        raise ValueError("Unrecognized canonical journal")
    snap = json.loads(source.read_text())
    if snap.get("version") != "7" or snap.get("dialect") != "postgresql":
        raise ValueError("Expected generated Drizzle PostgreSQL v7 snapshot")
    tables = snap.get("tables")
    if not isinstance(tables, dict) or len(tables) != 12:
        raise ValueError("Expected exactly 12 declared application tables")
    candidates = [v for k,v in tables.items() if k in ("public.account", "account") or
                  (isinstance(v,dict) and v.get("name") == "account" and v.get("schema", "public") == "public")]
    if len(candidates) != 1:
        raise ValueError("Could not uniquely locate public.account")
    account = candidates[0]
    indexes = account.get("indexes")
    if not isinstance(indexes, dict) or ACCOUNT_INDEX not in indexes:
        raise ValueError("Current schema snapshot lacks expected 0006 index")
    idx = indexes[ACCOUNT_INDEX]
    if idx.get("name") != ACCOUNT_INDEX or idx.get("isUnique") is not True:
        raise ValueError("Unexpected provider index metadata")
    cols = idx.get("columns")
    if not isinstance(cols, list) or len(cols) != 2 or not all(isinstance(v,dict) for v in cols):
        raise ValueError("Unexpected index column representation; review required")
    names = [v.get("expression") for v in cols]
    if names != ["provider_id", "account_id"]:
        raise ValueError(f"Unexpected provider index column order: {names}")
    post = copy.deepcopy(snap)
    pre = copy.deepcopy(post)
    del pre["tables"][next(k for k,v in pre["tables"].items() if v.get("name") == "account")]["indexes"][ACCOUNT_INDEX]
    # The generated snapshot describes the *post-0006* ORM schema. In the baseline
    # snapshot, only the one known provider index is removed. Historical SQL-only
    # policies/triggers are intentionally not represented by Drizzle snapshots.
    base_id = str(uuid.uuid5(uuid.NAMESPACE_URL, "sisukas/197/canonical-baseline/snapshot-v7"))
    post_id = str(uuid.uuid5(uuid.NAMESPACE_URL, "sisukas/197/provider-identity/snapshot-v7"))
    pre["id"], pre["prevId"] = base_id, "00000000-0000-0000-0000-000000000000"
    post["id"], post["prevId"] = post_id, base_id
    output.mkdir(parents=True)
    shutil.copy2(canonical / "0000_sisukas_baseline.sql", output)
    shutil.copy2(canonical / "0001_provider_identity.sql", output)
    (output / "meta").mkdir()
    shutil.copy2(canonical / "meta/_journal.json", output / "meta/_journal.json")
    for name,obj in (("0000_snapshot.json",pre),("0001_snapshot.json",post)):
        (output / "meta" / name).write_text(json.dumps(obj,indent=2,ensure_ascii=False)+"\n")
    print("PASS: staged two review-only Drizzle snapshots; repository files unchanged")

def main():
    p=argparse.ArgumentParser()
    p.add_argument("--generated",required=True,type=Path)
    p.add_argument("--canonical",required=True,type=Path)
    p.add_argument("--output",required=True,type=Path)
    args=p.parse_args()
    try: prepare(args.generated,args.canonical,args.output)
    except (ValueError, KeyError, OSError, TypeError) as e:
        print(f"FAIL: {e}",file=sys.stderr)
        sys.exit(1)

if __name__ == "__main__": main()
