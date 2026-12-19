-- GolfDB+ foundation migration. Apply atomically using psql -v ON_ERROR_STOP=1 -f.
BEGIN;
CREATE SCHEMA IF NOT EXISTS reference;

CREATE SCHEMA IF NOT EXISTS ingestion;

CREATE SCHEMA IF NOT EXISTS raw;

CREATE SCHEMA IF NOT EXISTS staging;

CREATE SCHEMA IF NOT EXISTS reconciliation;

CREATE SCHEMA IF NOT EXISTS data_quality;

CREATE SCHEMA IF NOT EXISTS lineage;

CREATE SCHEMA IF NOT EXISTS shot_tracking;

CREATE SCHEMA IF NOT EXISTS hole_tracking;

CREATE SCHEMA IF NOT EXISTS round_tracking;

CREATE SCHEMA IF NOT EXISTS event_tracking;

CREATE SCHEMA IF NOT EXISTS season_tracking;

CREATE SCHEMA IF NOT EXISTS career_tracking;

CREATE SCHEMA IF NOT EXISTS statistics;

CREATE SCHEMA IF NOT EXISTS strokes_gained;

CREATE SCHEMA IF NOT EXISTS caddy_zone;

CREATE SCHEMA IF NOT EXISTS player_ratings;

CREATE SCHEMA IF NOT EXISTS player_projections;

CREATE SCHEMA IF NOT EXISTS player_fame;

CREATE SCHEMA IF NOT EXISTS course_intelligence;

CREATE SCHEMA IF NOT EXISTS event_intelligence;

CREATE SCHEMA IF NOT EXISTS range_tracking;

CREATE SCHEMA IF NOT EXISTS predictions;

CREATE SCHEMA IF NOT EXISTS model_registry;

CREATE SCHEMA IF NOT EXISTS serving;

CREATE TABLE IF NOT EXISTS ingestion.schema_migration (version text PRIMARY KEY, applied_at timestamptz NOT NULL DEFAULT now());

CREATE TABLE IF NOT EXISTS ingestion.source_registry (source_key text PRIMARY KEY, source_kind text NOT NULL, enabled boolean NOT NULL DEFAULT false, config jsonb NOT NULL DEFAULT '{}'::jsonb);

INSERT INTO ingestion.source_registry(source_key,source_kind) VALUES ('pgatourpy','api'),('pgatourR','api'),('pga_tourcast','api'),('pga_range_tracker','api'),('golfastr','api'),('google_drive','file') ON CONFLICT DO NOTHING;

CREATE TABLE IF NOT EXISTS ingestion.collection_run (run_id uuid PRIMARY KEY DEFAULT gen_random_uuid(), source_key text NOT NULL REFERENCES ingestion.source_registry, status text NOT NULL CHECK(status IN ('pending','running','success','partial','failed')), started_at timestamptz NOT NULL DEFAULT now(), finished_at timestamptz, checkpoint jsonb, error_message text);

CREATE TABLE IF NOT EXISTS ingestion.file_manifest (file_id uuid PRIMARY KEY DEFAULT gen_random_uuid(), source_key text NOT NULL REFERENCES ingestion.source_registry, external_id text NOT NULL, revision text NOT NULL, file_name text NOT NULL, sha256 text, storage_uri text, size_bytes bigint CHECK(size_bytes>=0), status text NOT NULL DEFAULT 'pending', UNIQUE(source_key,external_id,revision));

CREATE TABLE IF NOT EXISTS reference.player (player_id uuid PRIMARY KEY DEFAULT gen_random_uuid(), pga_player_id text NOT NULL UNIQUE, player_name text NOT NULL);

CREATE TABLE IF NOT EXISTS reference.course (course_id uuid PRIMARY KEY DEFAULT gen_random_uuid(), pga_course_id text UNIQUE, course_name text NOT NULL);

CREATE TABLE IF NOT EXISTS reference.event (event_id uuid PRIMARY KEY DEFAULT gen_random_uuid(), tour_code text NOT NULL, season smallint NOT NULL, pga_event_id text NOT NULL, event_name text NOT NULL, UNIQUE(tour_code,season,pga_event_id));

CREATE TABLE IF NOT EXISTS reference.player_source_id (source_key text NOT NULL REFERENCES ingestion.source_registry, external_id text NOT NULL, player_id uuid NOT NULL REFERENCES reference.player, PRIMARY KEY(source_key,external_id));

CREATE TABLE IF NOT EXISTS event_tracking.player_event (player_event_id uuid PRIMARY KEY DEFAULT gen_random_uuid(), player_id uuid NOT NULL REFERENCES reference.player, event_id uuid NOT NULL REFERENCES reference.event, UNIQUE(player_id,event_id));

CREATE TABLE IF NOT EXISTS round_tracking.round (round_id uuid PRIMARY KEY DEFAULT gen_random_uuid(), player_event_id uuid NOT NULL REFERENCES event_tracking.player_event, round_number smallint NOT NULL CHECK(round_number>0), UNIQUE(player_event_id,round_number));

CREATE TABLE IF NOT EXISTS hole_tracking.hole (hole_id uuid PRIMARY KEY DEFAULT gen_random_uuid(), round_id uuid NOT NULL REFERENCES round_tracking.round, course_id uuid REFERENCES reference.course, hole_number smallint NOT NULL CHECK(hole_number BETWEEN 1 AND 18), occurrence smallint NOT NULL DEFAULT 1 CHECK(occurrence>0), par smallint, score smallint, UNIQUE(round_id,hole_number,occurrence));

CREATE TABLE IF NOT EXISTS shot_tracking.shot (shot_id uuid PRIMARY KEY DEFAULT gen_random_uuid(), hole_id uuid NOT NULL REFERENCES hole_tracking.hole, shot_number smallint NOT NULL CHECK(shot_number>0), shot_type text, distance_yards numeric, source_file_id uuid REFERENCES ingestion.file_manifest, UNIQUE(hole_id,shot_number));

CREATE TABLE IF NOT EXISTS model_registry.model (model_key text PRIMARY KEY, owner_schema text NOT NULL, description text NOT NULL);

CREATE TABLE IF NOT EXISTS model_registry.model_version (model_key text NOT NULL REFERENCES model_registry.model, version text NOT NULL, config jsonb NOT NULL DEFAULT '{}'::jsonb, PRIMARY KEY(model_key,version));

CREATE TABLE IF NOT EXISTS model_registry.model_run (run_id uuid PRIMARY KEY DEFAULT gen_random_uuid(), model_key text NOT NULL, version text NOT NULL, status text NOT NULL CHECK(status IN ('pending','running','success','partial','failed')), input_snapshot text NOT NULL, started_at timestamptz NOT NULL DEFAULT now(), finished_at timestamptz, FOREIGN KEY(model_key,version) REFERENCES model_registry.model_version);

INSERT INTO model_registry.model VALUES ('statistics','statistics','statistics engine'),('strokes_gained','strokes_gained','strokes gained engine'),('caddy_zone','caddy_zone','caddy zone engine'),('player_ratings','player_ratings','player ratings engine'),('player_projections','player_projections','player projections engine'),('player_fame','player_fame','player fame engine'),('course_intelligence','course_intelligence','course intelligence engine'),('event_intelligence','event_intelligence','event intelligence engine'),('range_tracking','range_tracking','range tracking engine'),('predictions','predictions','predictions engine'),('career_tracking','career_tracking','career tracking engine'),('shot_tracking','shot_tracking','shot tracking engine') ON CONFLICT DO NOTHING;

INSERT INTO ingestion.schema_migration(version) VALUES ('0001_foundation') ON CONFLICT DO NOTHING;
COMMIT;
