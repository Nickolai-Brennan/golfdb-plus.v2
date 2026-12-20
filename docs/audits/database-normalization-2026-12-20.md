# GolfDB+ live database normalization audit — 2026-12-20

Scope: `Nickolai-Brennan/golfdb-plus.v2` and `Nickolai-Brennan/GolfDBPlus_DashboardDesign`. Source: read-only Neon SQL against project `royal-hall-66163212`, database `golfdb_plus`, primary branch; existing GitHub migrations and open PRs.

## Observed state

- PostgreSQL 18; 38 BASE TABLES in 14 schemas containing tables.
- Applied migration versions: `0001_foundation`, `0002_analytics_catalog`, `0003_service_roles`, `0004_event_course_setup`.
- Tracked SQL files: versions 0001 through 0005. **0005_weather_tracker is pending**, not a live model deployment.
- Players: 350; player external ID mappings: 350 (ESPN); events: 48; event source mappings: 48; schedule-source rows: 49 (one unmatched).
- Courses: 0; TOURCAST shots: 0; ingestion registered datasets: 10.
- File manifests: 1; imported dataset-file records: 1; collection runs: 0; successful collection runs: 0. The imported flag is *not evidence of end-to-end validated ingestion*.
- Existing database metadata PR #1 is mergeable but only updates a snapshot. Dashboard PR #4 passes its three reported workflows as of its head SHA, but does not establish live data API coverage.

## Structural findings / normalization queue

| Priority | Finding | Required corrective step | Gate |
| --- | --- | --- | --- |
| P0 | Source-file status exists without a successful collection run | Link imported dataset_files to proven ingestion run and validation evidence; document historic imports as unverified until reconciled | Collection provenance query yields no unproven imports |
| P0 | Database tables have no fully integrated dashboard API | Define a single versioned response contract; do not show placeholder measurements as live | Schema/fixture contract tests |
| P0 | Version 0005 migration pending | Apply **only** on a disposable preview branch first; review before production | Preview migration passes and roles/constraints verified |
| P1 | No courses or shot data | Build authenticated, resumable collectors with id crosswalk, deduplication, coverage and reconciliation | Count and checksum vs trusted upstream, by round/hole |
| P1 | Event source ID uses (source_key, external_id, event_id) PK | Confirm reuse of IDs across season/tour; preserve event multiplicity intentionally and add explicit scoping if needed | No ambiguous external event resolution |
| P1 | Schedule external key uses (source_key, external_id) without season in PK | Assess multi-season external ID reuse before altering PK | All source-season rows retain identity |
| P1 | Shot numbering unique (hole_id, shot_number) | Verify penalties, provisional shots, replays and missing records without silently overwriting | Raw-to-canonical completeness check |
| P1 | `lineage.asset_lineage` UNIQUE contains nullable `run_id` | Consider UNIQUE NULLS NOT DISTINCT or partial index after duplicate audit | No duplicate provenance edges |
| P2 | Radar and coordinate fields use floating-point | Enforce finite ranges, reference-frame metadata and unit contract in adapters | Impossible-value and unit tests |
| P2 | Model outputs accept flexible JSON payload | Add schema-versioned validation for each model before release | JSON schema and holdout checks |

## Actions deliberately excluded

No live schema migrations, drops, column renames, data rewrites, forced PR merges or credential exposure. Historical migrations remain immutable. Every future DDL change requires a new numbered migration and preview-branch verification.

## Recommended ordering

First merge or refresh metadata PR #1 after reconciling the live status and review workflow checks. Next land shared API contracts and tests. Then validate on Neon preview; only afterward review deployment and production migrations. Keep the dashboard PR independently reviewable and gate it on API conformance before exposing live results.
