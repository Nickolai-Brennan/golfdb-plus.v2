-- 0005: register the WTR-v1-pilot weather model for GolfDB+ Models.
-- Catalog only: this migration does not retrieve weather or enable live providers.
BEGIN;
CREATE SCHEMA IF NOT EXISTS weather_tracking;
INSERT INTO model_registry.model(model_key,owner_schema,description)
VALUES ('weather_tracker','weather_tracking','GolfDB+ Weather Tracker: weighted temperature, humidity, wind, rain and gust rating, with coverage controls')
ON CONFLICT (model_key) DO NOTHING;
INSERT INTO model_registry.model_version(model_key,version,config)
VALUES ('weather_tracker','WTR-v1-pilot','{"source_repository":"Nickolai-Brennan/models-metrics","source_path":"models/weather","temperature_weight":0.25,"humidity_weight":0.10,"wind_weight":0.30,"precipitation_weight":0.20,"gust_weight":0.15,"minimum_coverage":0.5,"release_status":"pilot","score_min":-5,"score_max":5}'::jsonb)
ON CONFLICT (model_key,version) DO NOTHING;
INSERT INTO model_registry.formula(formula_key,version,expression,input_schema,output_schema,validation_status)
VALUES (
  'weather_rating','WTR-v1-pilot',
  'components=piecewise_source_thresholds;coverage=sum(weights of valid components);observed=sum(weight*component_score)/coverage when coverage>0;adjusted=sum(weight*component_score) when coverage>=0.5',
  '{"temp_f":"number|null","humidity":"number|null","wind_mph":"number|null","precip_mm":"number|null","gust_mph":"number|null","timezone":"UTC"}'::jsonb,
  '{"formula":"WTR-v1-pilot","metric_coverage":"0..1","observed":"number|null","adjusted":"number|null"}'::jsonb,
  'pilot')
ON CONFLICT (formula_key,version) DO NOTHING;
INSERT INTO statistics.metric_definition(metric_key,description,formula_version,unit,grain,status)
VALUES ('wtr.weather_rating','Weighted weather rating, only populated when coverage >= 0.5','WTR-v1-pilot','rating (-5..5)','event/course/UTC hour','pilot'),
('wtr.observed_rating','Available-component normalized weather score','WTR-v1-pilot','rating (-5..5)','event/course/UTC hour','pilot'),
('wtr.component_coverage','Fraction of configured weather weights with valid input','WTR-v1-pilot','fraction (0..1)','event/course/UTC hour','pilot')
ON CONFLICT (metric_key) DO NOTHING;
CREATE TABLE IF NOT EXISTS weather_tracking.hourly_observation (
  observation_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  event_id uuid REFERENCES reference.event(event_id),
  course_id uuid NOT NULL REFERENCES reference.course(course_id),
  observed_hour_utc timestamptz NOT NULL,
  provider text NOT NULL,
  provider_model text NOT NULL DEFAULT 'unspecified',
  coordinate_revision text NOT NULL,
  source_revision text NOT NULL,
  temp_f double precision,
  humidity double precision CHECK (humidity BETWEEN 0 AND 100),
  wind_mph double precision CHECK (wind_mph>=0),
  precip_mm double precision CHECK (precip_mm>=0),
  gust_mph double precision CHECK (gust_mph>=0),
  input_data jsonb NOT NULL DEFAULT '{}'::jsonb,
  provenance jsonb NOT NULL DEFAULT '{}'::jsonb,
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT uq_weather_observation UNIQUE (course_id,event_id,observed_hour_utc,provider,provider_model,coordinate_revision,source_revision),
  CONSTRAINT ck_weather_hour CHECK (date_trunc('hour',observed_hour_utc)=observed_hour_utc)
);
-- The source identity includes nullable event_id: PostgreSQL unique indexes normally
-- treat NULL as distinct, so create a second index for event-independent observations.
CREATE UNIQUE INDEX IF NOT EXISTS uq_weather_observation_no_event
 ON weather_tracking.hourly_observation(course_id,observed_hour_utc,provider,provider_model,coordinate_revision,source_revision)
 WHERE event_id IS NULL;
CREATE TABLE IF NOT EXISTS weather_tracking.rating (
  observation_id bigint NOT NULL REFERENCES weather_tracking.hourly_observation(observation_id),
  model_key text NOT NULL DEFAULT 'weather_tracker',
  model_version text NOT NULL DEFAULT 'WTR-v1-pilot',
  metric_coverage double precision NOT NULL CHECK (metric_coverage BETWEEN 0 AND 1),
  observed_rating double precision,
  adjusted_rating double precision,
  calculated_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY(observation_id,model_key,model_version),
  FOREIGN KEY (model_key,model_version) REFERENCES model_registry.model_version(model_key,version),
  CHECK (observed_rating IS NULL OR observed_rating BETWEEN -5 AND 5),
  CHECK (adjusted_rating IS NULL OR adjusted_rating BETWEEN -5 AND 5),
  CHECK (metric_coverage >= 0.5 OR adjusted_rating IS NULL),
  CHECK (metric_coverage > 0 OR observed_rating IS NULL)
);
CREATE INDEX IF NOT EXISTS idx_weather_course_hour
 ON weather_tracking.hourly_observation(course_id,observed_hour_utc DESC);
CREATE INDEX IF NOT EXISTS idx_weather_event_hour
 ON weather_tracking.hourly_observation(event_id,observed_hour_utc DESC);
INSERT INTO serving.api_resource(resource_key,entity_type,model_key,route_pattern,enabled,description)
VALUES ('weather_tracker','course','weather_tracker','/v1/models/weather-tracker',false,'Pilot weather model catalog; use model version and coverage; no live service enabled')
ON CONFLICT (resource_key) DO NOTHING;
INSERT INTO ingestion.schema_migration(version) VALUES ('0005_weather_tracker') ON CONFLICT DO NOTHING;
COMMIT;
