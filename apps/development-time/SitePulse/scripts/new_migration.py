#!/usr/bin/env python3
"""Create an empty SQL migration named with a UTC timestamp.

    python3 scripts/new_migration.py add_unit_floor

Sequential numbers collide when branches are developed in parallel; a
timestamp does not. build.rs registers the file, so nothing else needs editing.
"""

from __future__ import annotations

import argparse
import json
import pathlib
import re
import sys
from datetime import datetime, timezone

MIGRATIONS_DIR = pathlib.Path(__file__).resolve().parents[1] / "backend" / "migrations"


def create(name: str, directory: pathlib.Path, now: datetime) -> pathlib.Path:
    slug = re.sub(r"[^a-z0-9]+", "_", name.lower()).strip("_")
    if not slug:
        raise ValueError("the name needs at least one letter or digit")
    path = directory / f"V{now.astimezone(timezone.utc):%Y%m%d%H%M%S}__{slug}.sql"
    if list(directory.glob(f"{path.name.split('__')[0]}__*.sql")):
        raise ValueError("a migration with this timestamp exists; run again")
    path.write_text(f"-- {slug.replace('_', ' ')}\\n", encoding="utf-8")
    return path


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("name", help="short English description, e.g. add_unit_floor")
    parser.add_argument("--json", action="store_true", help="machine-readable output")
    args = parser.parse_args(argv)
    try:
        path = create(args.name, MIGRATIONS_DIR, datetime.now(timezone.utc))
    except ValueError as error:
        print(f"error: {error}", file=sys.stderr)
        return 1
    print(json.dumps({"path": str(path)}) if args.json else path)
    return 0


if __name__ == "__main__":
    sys.exit(main())
