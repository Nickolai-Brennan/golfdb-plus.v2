#!/usr/bin/env python3
"""Apply pending numbered SQL migrations ONLY to a Neon preview branch in CI."""
from __future__ import annotations

import os
import subprocess
import sys

import psycopg

from golfdb_sync import MIGRATIONS, migration_versions


def versions_in_database(url: str) -> list[str]:
    # Read-only inspection; no migration can execute through this connection.
    with psycopg.connect(
        url, connect_timeout=15, options="-c default_transaction_read_only=on"
    ) as conn:
        with conn.cursor() as cursor:
            cursor.execute("SELECT current_database()")
            if cursor.fetchone()[0] != "golfdb_plus":
                raise RuntimeError("Unexpected database name")
            cursor.execute(
                "SELECT version FROM ingestion.schema_migration ORDER BY version"
            )
            return [row[0] for row in cursor.fetchall()]


def main() -> int:
    url = os.environ.get("DATABASE_URL", "")
    branch = os.environ.get("NEON_PREVIEW_BRANCH_ID", "")
    if not url or not branch.startswith("br-"):
        raise RuntimeError("Refusing migrations outside a named Neon preview branch")
    tracked = migration_versions()
    applied = versions_in_database(url)

    missing_local = sorted(set(applied) - set(tracked))
    if missing_local:
        raise RuntimeError(f"Applied versions missing from repository: {missing_local}")
    pending = [version for version in tracked if version not in applied]
    if applied and any(version < max(applied) for version in pending):
        raise RuntimeError("Out-of-order migration: an earlier version was skipped")

    env = os.environ.copy()
    # PGDATABASE accepts a PostgreSQL URI. Avoid exposing it in process arguments.
    env.pop("DATABASE_URL", None)
    env["PGDATABASE"] = url

    for version in pending:
        file = MIGRATIONS / f"{version}.sql"
        print(f"Validating {file.name} on isolated Neon branch", flush=True)
        subprocess.run(
            ["psql", "-X", "-v", "ON_ERROR_STOP=1", "-f", str(file)],
            env=env,
            check=True,
        )
        applied_after = versions_in_database(url)
        if version not in applied_after:
            raise RuntimeError(f"{file.name} did not register itself in schema_migration")

    final = versions_in_database(url)
    if set(final) != set(tracked):
        raise RuntimeError("Preview database migrations do not match Git")
    print(f"PASS: {len(final)} migrations validated on preview branch")
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (RuntimeError, psycopg.Error, subprocess.CalledProcessError) as error:
        print(f"Migration validation failed: {type(error).__name__}", file=sys.stderr)
        raise SystemExit(1)
