-- GolfDB+ analytics and ingestion catalog migration.
-- Apply on a direct connection. Idempotent DDL; transactional execution.
BEGIN;
CREATE TABLE IF NOT EXISTS ingestion.dataset (dataset_key text PRIMARY KEY, source_key text NOT NULL REFERENCES ingestion.source_registry, entity_type text NOT NULL, grain text NOT NULL, description text, enabled boolean NOT NULL DEFAULT false);

CREATE TABLE IF NOT EXISTS ingestion.dataset_file (dataset_key text NOT NULL REFERENCES ingestion.dataset, file_id uuid NOT NULL REFERENCES ingestion.file_manifest, acquired_at timestamptz NOT NULL DEFAULT now(), status text NOT NULL DEFAULT 'pending', row_count bigint, PRIMARY KEY(dataset_key,file_id));

CREATE TABLE IF NOT EXISTS data_quality.validation_issue (issue_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY, run_id uuid REFERENCES ingestion.collection_run, dataset_key text REFERENCES ingestion.dataset, severity text NOT NULL CHECK (severity IN ('info','warning','error','critical')), issue_code text NOT NULL, record_key jsonb, details jsonb, detected_at timestamptz NOT NULL DEFAULT now());

CREATE TABLE IF NOT EXISTS reconciliation.identity_evidence (evidence_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY, entity_type text NOT NULL CHECK (entity_type IN ('player','course','event')), source_key text NOT NULL REFERENCES ingestion.source_registry, external_id text NOT NULL, matched_uuid uuid, status text NOT NULL DEFAULT 'unreviewed', evidence jsonb NOT NULL DEFAULT '{}'::jsonb, reviewed_at timestamptz);

CREATE TABLE IF NOT EXISTS lineage.asset_lineage (lineage_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY, source_asset text NOT NULL, target_asset text NOT NULL, transformation_version text NOT NULL, run_id uuid REFERENCES ingestion.collection_run, created_at timestamptz NOT NULL DEFAULT now(), UNIQUE(source_asset,target_asset,transformation_version,run_id));

CREATE TABLE IF NOT EXISTS reference.course_hole (course_hole_id uuid PRIMARY KEY DEFAULT gen_random_uuid(), course_id uuid NOT NULL REFERENCES reference.course, hole_number smallint NOT NULL CHECK (hole_number BETWEEN 1 AND 18), par smallint CHECK(par BETWEEN 3 AND 6), yardage integer CHECK(yardage>0), UNIQUE(course_id,hole_number));

CREATE TABLE IF NOT EXISTS reference.event_source_id (source_key text NOT NULL REFERENCES ingestion.source_registry, external_id text NOT NULL, event_id uuid NOT NULL REFERENCES reference.event, PRIMARY KEY(source_key,external_id,event_id));

CREATE TABLE IF NOT EXISTS reference.course_source_id (source_key text NOT NULL REFERENCES ingestion.source_registry, external_id text NOT NULL, course_id uuid NOT NULL REFERENCES reference.course, PRIMARY KEY(source_key,external_id));

CREATE TABLE IF NOT EXISTS shot_tracking.shot_coordinates (shot_id uuid PRIMARY KEY REFERENCES shot_tracking.shot, coordinate_system text NOT NULL, start_x double precision, start_y double precision, start_z double precision, end_x double precision, end_y double precision, end_z double precision, source_revision text, metadata jsonb NOT NULL DEFAULT '{}'::jsonb);

CREATE TABLE IF NOT EXISTS shot_tracking.shot_trajectory (shot_id uuid NOT NULL REFERENCES shot_tracking.shot, sample_index integer NOT NULL CHECK(sample_index>=0), elapsed_ms integer CHECK(elapsed_ms>=0), x double precision, y double precision, z double precision, PRIMARY KEY(shot_id,sample_index));

CREATE TABLE IF NOT EXISTS shot_tracking.shot_radar (shot_id uuid PRIMARY KEY REFERENCES shot_tracking.shot, ball_speed_mph double precision, club_speed_mph double precision, spin_rpm double precision, apex_ft double precision, smash_factor double precision, launch_angle_deg double precision, metadata jsonb NOT NULL DEFAULT '{}'::jsonb);

CREATE TABLE IF NOT EXISTS statistics.round_stat (round_id uuid NOT NULL REFERENCES round_tracking.round, metric_key text NOT NULL, metric_version text NOT NULL, metric_value double precision, metric_unit text, coverage jsonb NOT NULL DEFAULT '{}'::jsonb, PRIMARY KEY(round_id,metric_key,metric_version));

CREATE TABLE IF NOT EXISTS statistics.metric_definition (metric_key text PRIMARY KEY, description text NOT NULL, formula_version text, unit text, grain text NOT NULL, status text NOT NULL DEFAULT 'draft');

CREATE TABLE IF NOT EXISTS strokes_gained.baseline (baseline_key text NOT NULL, version text NOT NULL, shot_context text NOT NULL, distance_unit text NOT NULL, distance_lower numeric NOT NULL, distance_upper numeric NOT NULL, expected_strokes double precision NOT NULL, sample_size integer CHECK(sample_size>=0), source_snapshot text NOT NULL, PRIMARY KEY(baseline_key,version,shot_context,distance_lower,distance_upper));

CREATE TABLE IF NOT EXISTS strokes_gained.shot_value (shot_id uuid NOT NULL REFERENCES shot_tracking.shot, baseline_key text NOT NULL, baseline_version text NOT NULL, sg_value double precision, coverage_status text NOT NULL DEFAULT 'pending', PRIMARY KEY(shot_id,baseline_key,baseline_version));

CREATE TABLE IF NOT EXISTS model_registry.formula (formula_key text NOT NULL, version text NOT NULL, expression text NOT NULL, input_schema jsonb NOT NULL DEFAULT '{}'::jsonb, output_schema jsonb NOT NULL DEFAULT '{}'::jsonb, validation_status text NOT NULL DEFAULT 'draft', PRIMARY KEY(formula_key,version));

CREATE TABLE IF NOT EXISTS model_registry.model_dependency (model_key text NOT NULL REFERENCES model_registry.model, depends_on_key text NOT NULL REFERENCES model_registry.model, PRIMARY KEY(model_key,depends_on_key), CHECK(model_key <> depends_on_key));

CREATE TABLE IF NOT EXISTS model_registry.model_output (model_key text NOT NULL, model_version text NOT NULL, entity_type text NOT NULL, entity_id uuid NOT NULL, snapshot_id text NOT NULL, payload jsonb NOT NULL, calculated_at timestamptz NOT NULL DEFAULT now(), PRIMARY KEY(model_key,model_version,entity_type,entity_id,snapshot_id), FOREIGN KEY(model_key,model_version) REFERENCES model_registry.model_version);

CREATE TABLE IF NOT EXISTS serving.api_resource (resource_key text PRIMARY KEY, entity_type text NOT NULL, model_key text REFERENCES model_registry.model, route_pattern text NOT NULL UNIQUE, enabled boolean NOT NULL DEFAULT false, description text);

CREATE TABLE IF NOT EXISTS range_tracking.practice_session (session_id uuid PRIMARY KEY DEFAULT gen_random_uuid(), player_id uuid REFERENCES reference.player, source_key text NOT NULL REFERENCES ingestion.source_registry, external_session_id text NOT NULL, session_date date, metadata jsonb NOT NULL DEFAULT '{}'::jsonb, UNIQUE(source_key,external_session_id));

CREATE TABLE IF NOT EXISTS range_tracking.practice_shot (practice_shot_id uuid PRIMARY KEY DEFAULT gen_random_uuid(), session_id uuid NOT NULL REFERENCES range_tracking.practice_session, shot_number integer NOT NULL CHECK(shot_number>0), metrics jsonb NOT NULL DEFAULT '{}'::jsonb, UNIQUE(session_id,shot_number));

CREATE INDEX IF NOT EXISTS idx_shot_hole ON shot_tracking.shot(hole_id);

CREATE INDEX IF NOT EXISTS idx_trajectory_shot ON shot_tracking.shot_trajectory(shot_id);

CREATE INDEX IF NOT EXISTS idx_round_stat_metric ON statistics.round_stat(metric_key,metric_version);

CREATE INDEX IF NOT EXISTS idx_model_output_entity ON model_registry.model_output(entity_type,entity_id);

CREATE INDEX IF NOT EXISTS idx_validation_run ON data_quality.validation_issue(run_id);

INSERT INTO ingestion.dataset(dataset_key,source_key,entity_type,grain,description) VALUES ('drive_player_ids','google_drive','player','player source ID','Player ID crosswalk'),('drive_event_ids','google_drive','event','event source ID','Event ID crosswalk'),('drive_schedule','google_drive','event','event-season','PGA TOUR schedule'),('drive_leaderboards','google_drive','event','event-player','Tournament leaderboard results'),('drive_course_setup','google_drive','course','event-round-hole','Course setup and pin data'),('drive_holes','google_drive','hole','player-round-hole','Hole-by-hole scoring'),('drive_shots','google_drive','shot','player-round-hole-shot','TOURCAST shot tracking'),('drive_strokes_gained','google_drive','metric','player-season','Strokes gained statistics'),('drive_skill_ratings','google_drive','metric','player-period','Player skill ratings'),('drive_historical_results','google_drive','event','historical-event-player','Historical PGA results') ON CONFLICT DO NOTHING;

INSERT INTO model_registry.model_version(model_key,version) SELECT model_key,'0.1.0-draft' FROM model_registry.model ON CONFLICT DO NOTHING;

INSERT INTO serving.api_resource(resource_key,entity_type,model_key,route_pattern,description) VALUES ('player_ratings','player','player_ratings','/v1/players/{player_id}/ratings','Player rating snapshots'),('player_projections','player','player_projections','/v1/players/{player_id}/projections','Player future ratings'),('player_fame','player','player_fame','/v1/players/{player_id}/fame','Player fame score'),('course_difficulty','course','course_intelligence','/v1/courses/{course_id}/difficulty','Course difficulty metrics'),('event_predictions','event','predictions','/v1/events/{event_id}/predictions','Tournament predictions'),('shot_caddy_zone','shot','caddy_zone','/v1/shots/{shot_id}/caddy-zone','Caddy Zone result') ON CONFLICT DO NOTHING;

INSERT INTO ingestion.schema_migration(version) VALUES ('0002_analytics_catalog') ON CONFLICT DO NOTHING;
COMMIT;
