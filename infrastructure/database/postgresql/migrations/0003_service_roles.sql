-- Service group roles; login provisioning is separate.
BEGIN;
CREATE ROLE golfdb_api_reader NOLOGIN;
CREATE ROLE golfdb_ingest_writer NOLOGIN;
GRANT USAGE ON SCHEMA reference, serving TO golfdb_api_reader;
GRANT SELECT ON ALL TABLES IN SCHEMA reference, serving TO golfdb_api_reader;
GRANT USAGE ON SCHEMA ingestion, reference TO golfdb_ingest_writer;
GRANT SELECT, INSERT, UPDATE ON ALL TABLES IN SCHEMA ingestion, reference TO golfdb_ingest_writer;
INSERT INTO ingestion.schema_migration(version) VALUES ('0003_service_roles');
COMMIT;
