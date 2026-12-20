# GolfDB+ — Neon and external workflow synchronization

## Purpose

Keep **Nickolai-Brennan/golfdb-plus.v2** aligned with the **Neon golfdb_plus** database
(project `royal-hall-66163212`) and supported upstream source workflows.
This process never commits credentials, raw shots, personal records or full dataset
exports to GitHub. It writes a **metadata snapshot** and opens a reviewable PR.

## Workflow inventory

| File | Behavior |
| --- | --- |
| `.github/workflows/neon_workflow.yml` | Existing pull-request Neon preview branch lifecycle, corrected for `golfdb_plus`. |
| `.github/workflows/golfdb-migration-validation.yml` | Static migration checks plus SQL execution against an isolated Neon branch. Never applies SQL to production. |
| `.github/workflows/golfdb-repository-sync.yml` | Scheduled and event-driven read-only Neon inspection; PR with metadata changes. |

Code:
- `scripts/golfdb_sync.py`: validates numbered migrations and builds a stable metadata snapshot.
- `scripts/golfdb_migration_ci.py`: runs **pending** migrations only against a temporary Neon branch.
- `tests/test_golfdb_sync.py`: source-event validation and migration naming tests.
- `catalog/snapshots/golfdb-state.json`: created after the first successful synchronization.

## Initial GitHub configuration

1. Set repository variable `NEON_PROJECT_ID=royal-hall-66163212`
   (a matching project-ID fallback is included in the workflows).
2. Set GitHub Actions secret `NEON_API_KEY` to a valid key with access to
   this Neon project. This is required for preview-branch creation/deletion.
3. **Recommended:** set `NEON_SYNC_DATABASE_URL` to a separate read-only
   PostgreSQL role's direct connection URI. If this secret is omitted, the
   sync script obtains the owner's connection URI using `NEON_API_KEY`
   and forces read-only transactions. That fallback has broader credentials.
4. In GitHub **Settings → Actions → General → Workflow permissions**, enable
   **Allow GitHub Actions to create and approve pull requests**. The workflow
   uses the built-in `GITHUB_TOKEN` for a **metadata-only PR**.
5. Require checks and reviewer approval before merging migration PRs.
   Configure branch protection or rulesets outside this repository.
6. Review the initial Actions runs and set any repository-specific notification
   or workflow settings. There is no automatic deployment to production.

### What triggers a snapshot?

- **Every 6 hours** (UTC cron): reconcile changes missed by events.
- **Neon PR workflow completed successfully**: reconcile Neon metadata.
- **Push to main that changes migrations or the sync script**.
- **Manual workflow dispatch** with optional source and revision.
- **Authenticated repository dispatch** with any of:
  `neon_changed`, `external_source_updated`,
  `ingestion_completed`, `model_updated`.

Neon is *not* guaranteed to emit a GitHub event for every SQL write or data
change. External collectors must send the dispatch event described below when
they finish. Otherwise, the six-hour scheduled reconciliation is the fallback.

## Notifying GitHub from external workflows

External systems must authenticate to GitHub and have permission to dispatch
repository events. Use a limited-scope GitHub App installation token or other
appropriate credential. Never send API keys or raw records in `client_payload`.

```bash
# Example: from a completed pga_tourcast collector pipeline.
# GH_DISPATCH_TOKEN is a secret held by the external runner.
curl --fail-with-body --request POST \
  --url "https://api.github.com/repos/Nickolai-Brennan/golfdb-plus.v2/dispatches" \
  --header "Authorization: Bearer $GH_DISPATCH_TOKEN" \
  --header "Accept: application/vnd.github+json" \
  --header "X-GitHub-Api-Version: 2022-11-28" \
  --data '{
    "event_type": "ingestion_completed",
    "client_payload": {
      "source_key": "pga_tourcast",
      "revision": "2026-12-20-r1"
    }
  }'
```

Supported `source_key`: `neon`, `google_drive`, `pgatourpy`,
`pgatourR`, `pga_tourcast`, `pga_range_tracker`, `golfastr`.

**Meaning of a revision signal:** An external workflow claims that a source
revision changed. This is **not evidence of an import**, and never inserts rows
into PostgreSQL. Verified ingestion counts and source statuses are read
independently from Neon's ingest tables.

## Migration rules

1. A new schema change requires an immutable, numbered SQL file such as
   `0004_new_feature.sql`; numbers must remain contiguous.
2. Every file must contain explicit `BEGIN;` and `COMMIT;` statements and
   insert its own version into `ingestion.schema_migration`.
3. PR CI rejects edits/deletions to historical migration files.
4. PR CI creates a temporary Neon branch, runs **pending** SQL, verifies
   the migration registry, and deletes the temporary branch.
5. The workflows **never** automatically apply migrations to the production
   Neon branch. Production application is a separate reviewed operation after
   CI, database backups/recovery readiness and approval.

Static local check:

```bash
python -m unittest discover -s tests -p 'test_golfdb_sync.py' -v
python scripts/golfdb_sync.py --check
```

## What gets committed

A change-only JSON snapshot, produced by `scripts/golfdb_sync.py`:
- schema names, table names and a SHA-256 fingerprint of column definitions;
- migration versions already applied in Neon and pending versions in Git;
- registered source identifiers, model and dataset identifiers;
- aggregated manifest/import/successful-collection counts;
- opaque, validated external revision signals.

The snapshot intentionally **omits** source data, player records, tokens,
passwords, environment variables, error bodies and timestamps that would
cause a new PR on every scheduled run.

## Operational limitations

- **CI not yet proven live:** Workflow files exist, but Actions run success
  must be verified after secrets and repository permissions are configured.
- **GITHUB_TOKEN-created PRs:** GitHub may suppress or gate further workflows
  on bot-created PRs. Migration validation is independently run on ordinary
  contributor PRs and must be enforced by repository rules.
- **SQL migration immutability:** This workflow detects edited historical
  files via Git diff. It does not yet store checksums alongside previously
  executed migrations in the database.
- **No ingestion implemented:** Data acquisition clients are separate work.
  Dispatch events cannot replace source-specific authenticated collectors,
  validation or reconciliation.
- **No schema diff publication:** A fingerprint detects drift; it does not
  generate a detailed SQL migration from production changes.
- **Costs:** Periodic sync queries can wake Neon's compute and incur consumption.

## Failure investigation

Inspect **Actions → GolfDB+ Neon and External Repository Sync** and the
migration validation workflow. Typical failures:
- missing `NEON_API_KEY` / incorrect project access;
- repository setting disallows bot-created pull requests;
- GitHub-hosted runner cannot access the database;
- a production migration version has no matching file in Git;
- non-contiguous migration filenames or a migration that fails on preview;
- a dispatch payload includes an unsupported source or invalid revision.

All failures must remain visible. Never silently treat failed metadata
reconciliation or failed preview migration tests as a successful sync.
