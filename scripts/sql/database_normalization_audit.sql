-- Non-destructive diagnostic checks against the GolfDB+ canonical database.
-- File: scripts/sql/database_normalization_audit.sql
-- Execute read-only against a trusted database; never migrate production from this file.

-- 1. Current migration registry and migration counts.
SELECT version, applied_at FROM ingestion.schema_migration ORDER BY version;

-- 2. Base table count by schema; empty schemas will not appear.
SELECT table_schema, COUNT(*) AS base_tables
FROM information_schema.tables
WHERE table_type='BASE TABLE'
  AND table_schema NOT IN ('information_schema','pg_catalog')
GROUP BY table_schema ORDER BY table_schema;

-- 3. Canonical entity and collection evidence counts.
SELECT
 (SELECT COUNT(*) FROM reference.player) AS players,
 (SELECT COUNT(*) FROM reference.event) AS events,
 (SELECT COUNT(*) FROM reference.course) AS courses,
 (SELECT COUNT(*) FROM shot_tracking.shot) AS shots,
 (SELECT COUNT(*) FROM reference.schedule_source WHERE match_status='unmatched') AS unmatched_schedule_rows,
 (SELECT COUNT(*) FROM ingestion.dataset_file WHERE status='imported') AS declared_imported_files,
 (SELECT COUNT(*) FROM ingestion.collection_run WHERE status='success') AS successful_collections;

-- 4. Duplicate external IDs should only be considered errors where the
-- source + tour/season identity semantics guarantee uniqueness.
SELECT source_key, external_id, COUNT(DISTINCT event_id) AS mapped_events
FROM reference.event_source_id
GROUP BY source_key,external_id
HAVING COUNT(DISTINCT event_id)>1
ORDER BY mapped_events DESC,source_key,external_id;

-- 5. Check current identity consistency; database FKs cover the actual UUID joins.
SELECT COUNT(*) AS blank_pga_player_ids
FROM reference.player WHERE pga_player_id IS NULL OR btrim(pga_player_id)='';

-- 6. Identify imported files without a success-bearing collection run.
-- This is a signal for provenance review, not proof of a broken import:
-- the existing schema does not directly link dataset_file to collection_run.
SELECT df.dataset_key, df.file_id, df.status, df.row_count
FROM ingestion.dataset_file AS df
WHERE df.status='imported'
  AND NOT EXISTS (SELECT 1 FROM ingestion.collection_run WHERE status='success')
ORDER BY df.dataset_key,df.file_id;

-- 7. Candidate duplicates in nullable-run lineage uniqueness.
SELECT source_asset,target_asset,transformation_version,COUNT(*) AS duplicates
FROM lineage.asset_lineage
WHERE run_id IS NULL
GROUP BY source_asset,target_asset,transformation_version
HAVING COUNT(*)>1
ORDER BY duplicates DESC;
