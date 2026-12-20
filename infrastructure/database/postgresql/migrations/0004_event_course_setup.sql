BEGIN;
CREATE TABLE reference.schedule_source (source_key text NOT NULL REFERENCES ingestion.source_registry, external_id text NOT NULL, season smallint NOT NULL, event_name text NOT NULL, start_date date NOT NULL, end_date date NOT NULL CHECK(end_date>=start_date), event_id uuid REFERENCES reference.event, match_status text NOT NULL CHECK(match_status IN ('matched','unmatched')), PRIMARY KEY(source_key,external_id));
CREATE TABLE reference.event_course_setup (event_id uuid NOT NULL REFERENCES reference.event, course_id uuid NOT NULL REFERENCES reference.course, round_number smallint NOT NULL CHECK(round_number>0), hole_number smallint NOT NULL CHECK(hole_number BETWEEN 1 AND 18), par smallint NOT NULL, yardage integer NOT NULL CHECK(yardage>0), pin_x double precision, pin_y double precision, CHECK ((pin_x IS NULL)=(pin_y IS NULL)), PRIMARY KEY(event_id,course_id,round_number,hole_number));
GRANT SELECT ON reference.schedule_source,reference.event_course_setup TO golfdb_api_reader;
GRANT SELECT,INSERT,UPDATE ON reference.schedule_source,reference.event_course_setup TO golfdb_ingest_writer;
INSERT INTO ingestion.schema_migration(version) VALUES ('0004_event_course_setup');
COMMIT;
