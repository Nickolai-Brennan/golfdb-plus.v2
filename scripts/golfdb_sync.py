#!/usr/bin/env python3
"""GolfDB+ read-only Neon catalog synchronization.

Only schema/registry metadata is committed. No player rows, connection strings,
access tokens or raw payloads are written to the repository.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import sys
from urllib.parse import urlencode
from urllib.request import Request, urlopen

PROJECT_ID = "royal-hall-66163212"
DATABASE_NAME = "golfdb_plus"
SOURCE_KEYS = {
    "neon", "google_drive", "pgatourpy", "pgatourR",
    "pga_tourcast", "pga_range_tracker", "golfastr",
}
MIGRATION_PATTERN = re.compile(r"^(\d{4})_[a-z0-9_]+\.sql$")
REVISION_PATTERN = re.compile(r"^[A-Za-z0-9._:@/+ -]{1,128}$")
ROOT = Path(__file__).resolve().parents[1]
MIGRATIONS = ROOT / "infrastructure/database/postgresql/migrations"
SNAPSHOT = ROOT / "catalog/snapshots/golfdb-state.json"


def migration_versions(directory: Path = MIGRATIONS) -> list[str]:
    """Reject missing or out-of-order migrations before live database work."""
    files = sorted(directory.glob("*.sql"))
    versions: list[str] = []
    for file in files:
        match = MIGRATION_PATTERN.fullmatch(file.name)
        if not match:
            raise ValueError(f"Invalid migration filename: {file.name}")
        version = file.stem
        content = file.read_text(encoding="utf-8")
        if not re.search(r"(?im)^\s*BEGIN\s*;", content):
            raise ValueError(f"Migration lacks BEGIN: {file.name}")
        if not re.search(r"(?im)^\s*COMMIT\s*;", content):
            raise ValueError(f"Migration lacks COMMIT: {file.name}")
        versions.append(version)
    if not versions:
        raise ValueError("No SQL migrations found")
    numbers = [int(name[:4]) for name in versions]
    if numbers != list(range(1, len(numbers) + 1)):
        raise ValueError(f"Migration sequence has gaps or duplicates: {numbers}")
    return versions


def dispatch_signal(event_name: str, payload: dict) -> tuple[str, str] | None:
    """Accept only supported source identifiers and opaque, non-secret revisions."""
    if event_name == "repository_dispatch":
        values = payload.get("client_payload") or {}
    elif event_name == "workflow_dispatch":
        values = payload.get("inputs") or {}
    else:
        return None
    if not isinstance(values, dict):
        raise ValueError("Invalid dispatch payload")
    source = values.get("source_key")
    revision = values.get("revision")
    if source is None and revision is None:
        return None
    if not isinstance(source, str) or source not in SOURCE_KEYS:
        raise ValueError("Unknown source_key in dispatch event")
    if revision is None or revision == "":
        return None  # A signal still causes live Neon inspection.
    if not isinstance(revision, str) or not REVISION_PATTERN.fullmatch(revision):
        raise ValueError("Revision must be a short, non-secret identifier")
    return source, revision


def database_url() -> str:
    """Prefer a dedicated read-only URL; fall back to the existing Neon API key."""
    url = os.environ.get("NEON_SYNC_DATABASE_URL", "")
    if url:
        return url
    api_key = os.environ.get("NEON_API_KEY", "")
    if not api_key:
        raise RuntimeError(
            "Set NEON_SYNC_DATABASE_URL (preferred) or NEON_API_KEY in GitHub Actions secrets"
        )
    project_id = os.environ.get("NEON_PROJECT_ID", PROJECT_ID)
    if project_id != PROJECT_ID:
        raise RuntimeError("Refusing to sync a different Neon project")
    query = urlencode({
        "database_name": DATABASE_NAME,
        "role_name": "golfdb_owner",
        "pooled": "false",
    })
    request = Request(
        f"https://console.neon.tech/api/v2/projects/{PROJECT_ID}/connection_uri?{query}",
        headers={"Accept": "application/json", "Authorization": f"Bearer {api_key}"},
    )
    with urlopen(request, timeout=20) as response:
        result = json.load(response)
    uri = result.get("uri")
    if not isinstance(uri, str) or not uri.startswith("postgres"):
        raise RuntimeError("Neon did not return a connection URI")
    return uri


def collect_database_state(url: str) -> dict:
    """Query explicitly read-only metadata; no row-level golf data is retrieved."""
    import psycopg

    with psycopg.connect(
        url, connect_timeout=15, options="-c default_transaction_read_only=on"
    ) as connection:
        with connection.cursor() as cursor:
            cursor.execute("SELECT current_database()")
            if cursor.fetchone()[0] != DATABASE_NAME:
                raise RuntimeError("Connected to the wrong database")

            cursor.execute("""
                SELECT table_schema, table_name, column_name, data_type, is_nullable
                FROM information_schema.columns
                WHERE table_schema NOT IN ('information_schema', 'pg_catalog')
                  AND table_schema NOT LIKE 'pg_%'
                ORDER BY table_schema, table_name, ordinal_position
            """)
            columns = [list(row) for row in cursor.fetchall()]
            cursor.execute("""
                SELECT schema_name FROM information_schema.schemata
                WHERE schema_name NOT IN ('information_schema', 'pg_catalog', 'public')
                  AND schema_name NOT LIKE 'pg_%'
                ORDER BY schema_name
            """)
            schemas = [r[0] for r in cursor.fetchall()]
            cursor.execute("SELECT version FROM ingestion.schema_migration ORDER BY version")
            applied = [r[0] for r in cursor.fetchall()]
            cursor.execute("""
                SELECT source_key, source_kind, enabled
                FROM ingestion.source_registry ORDER BY source_key
            """)
            sources = [
                {"source_key": r[0], "kind": r[1], "enabled": r[2]}
                for r in cursor.fetchall()
            ]
            cursor.execute("SELECT dataset_key FROM ingestion.dataset ORDER BY dataset_key")
            datasets = [r[0] for r in cursor.fetchall()]
            cursor.execute("SELECT model_key FROM model_registry.model ORDER BY model_key")
            models = [r[0] for r in cursor.fetchall()]
            cursor.execute("""
                SELECT
                  (SELECT count(*) FROM ingestion.file_manifest),
                  (SELECT count(*) FROM ingestion.dataset_file WHERE status='imported'),
                  (SELECT count(*) FROM ingestion.collection_run WHERE status='success')
            """)
            manifest_count, imported_files, successful_runs = cursor.fetchone()

    tables = sorted({f"{r[0]}.{r[1]}" for r in columns})
    fingerprint = hashlib.sha256(
        json.dumps(columns, separators=(",", ":"), ensure_ascii=True).encode()
    ).hexdigest()
    return {
        "project_id": PROJECT_ID,
        "database": DATABASE_NAME,
        "schema_names": schemas,
        "table_names": tables,
        "schema_sha256": fingerprint,
        "applied_migrations": applied,
        "source_registry": sources,
        "registered_datasets": datasets,
        "models": models,
        "source_file_count": manifest_count,
        "imported_dataset_file_count": imported_files,
        "successful_collection_runs": successful_runs,
    }


def sync_snapshot(event_name: str, event: dict) -> dict:
    tracked = migration_versions()
    current = collect_database_state(database_url())
    applied = current["applied_migrations"]
    missing = sorted(set(applied) - set(tracked))
    if missing:
        raise RuntimeError(f"Applied Neon migrations missing from GitHub: {missing}")
    previous = {}
    # Keep unmerged upstream signals when a second dispatch arrives before
    # the automation PR has been reviewed and merged.
    prior = os.environ.get("GOLFDB_PREVIOUS_SNAPSHOT", "")
    if prior and Path(prior).is_file():
        previous = json.loads(Path(prior).read_text(encoding="utf-8"))
    elif SNAPSHOT.exists():
        previous = json.loads(SNAPSHOT.read_text(encoding="utf-8"))
    old_signals = previous.get("external_revision_signals", {})
    if not isinstance(old_signals, dict):
        old_signals = {}
    signals = {
        key: value
        for key, value in old_signals.items()
        if key in SOURCE_KEYS
        and isinstance(value, str)
        and REVISION_PATTERN.fullmatch(value)
    }
    signal = dispatch_signal(event_name, event)
    if signal:
        source, revision = signal
        signals[source] = revision
    result = {
        "schema_version": 1,
        "neon": current,
        "migration_status": {
            "tracked_versions": tracked,
            "pending_versions": [name for name in tracked if name not in applied],
        },
        "external_revision_signals": dict(sorted(signals.items())),
        "notice": "Signals indicate upstream revisions, NOT completed imports.",
    }
    SNAPSHOT.parent.mkdir(parents=True, exist_ok=True)
    SNAPSHOT.write_text(
        json.dumps(result, sort_keys=True, indent=2) + "\n", encoding="utf-8"
    )
    return result


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="Validate migration naming")
    parser.add_argument("--snapshot", action="store_true", help="Read Neon and update catalog")
    args = parser.parse_args()
    if args.check == args.snapshot:
        parser.error("Choose exactly one of --check or --snapshot")
    try:
        if args.check:
            print(f"Verified {len(migration_versions())} numbered migrations")
        else:
            event = {}
            event_path = os.environ.get("GITHUB_EVENT_PATH")
            if event_path and Path(event_path).is_file():
                event = json.loads(Path(event_path).read_text(encoding="utf-8"))
            result = sync_snapshot(os.environ.get("GITHUB_EVENT_NAME", ""), event)
            print(
                f"Verified Neon catalog: {len(result['neon']['table_names'])} tables, "
                f"{len(result['neon']['applied_migrations'])} applied migrations"
            )
        return 0
    except (ValueError, RuntimeError, OSError, KeyError) as error:
        # Never include an exception's database URL or API response body.
        print(f"GolfDB sync failed: {error}", file=sys.stderr)
        return 1
    except Exception as error:
        # Driver failures can contain connection details; log only the type.
        print(f"GolfDB sync failed: {type(error).__name__}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
