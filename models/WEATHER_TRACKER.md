# GolfDB+ Weather Tracker

**Model key:** `weather_tracker` · **Formula:** `WTR-v1-pilot` · **Status:** pilot / catalog-only

Canonical model: https://github.com/Nickolai-Brennan/models-metrics/tree/main/models/weather

The `golfdb-plus.v2` repository currently contains infrastructure, database migrations and sync scripts, **not a React/frontend application**. This integration registers Weather Tracker in the GolfDB+ model registry and provides a testable Python rating adapter. A database/serving record does **not** mean the Models page is displayed or that an API route is live.

## Model placement

Models → Weather Tracker

Suggested page content: event/course/date selector, hourly temperature, relative humidity, wind, gusts and precipitation; WTR rating; formula coverage, UTC source time, provenance and provider; round and tee-time comparisons. Do not infer player-shot weather from tee-time-only data.

## Existing implementation

- `models/weather_tracker.py`: deterministic pilot formula; no networking.
- `tests/test_weather_tracker.py`: synthetic and edge-case tests.
- `infrastructure/database/postgresql/migrations/0005_weather_tracker.sql`: model/version/formula/metrics registry and weather observation/rating tables; inactive API resource.
- [Source README](https://github.com/Nickolai-Brennan/models-metrics/tree/main/models/weather/README.md) and [validation report](https://github.com/Nickolai-Brennan/models-metrics/tree/main/models/weather/validation/sony_2026_summary.json).

## Data contract

Input weather units: temp_f (F), humidity (%), wind_mph (mph), precip_mm (mm/hour), gust_mph (mph); each may be null. Output has `model_key`, `formula`, `metric_coverage` (0–1), `observed` (available-components normalized score), and `adjusted` (weighted score or null when coverage below 50%). Approximately −5 to +5, not expected strokes or forecast win probability.

The existing source Sony Open 2026 file reports 120 hourly observations, 388 matched tee-time records, 85% formula coverage, no gust coverage and `season_release=false`. These are archived figures, not fresh validation. Course coordinate revision is still candidate-v1.

## Commands

```bash
# Offline model unit tests
python -m unittest discover -s tests -p 'test_weather_tracker.py' -v

# Validate numbering and transaction boundaries for all migrations
python scripts/golfdb_sync.py --check

# Apply migration only to a reviewed preview/development database:
psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f infrastructure/database/postgresql/migrations/0005_weather_tracker.sql
```

Only apply to a reviewed target. Never use production credentials as a default.

## Serving contract

Future `GET /v1/models/weather-tracker?course_id=<uuid>&event_id=<uuid>&start=<UTC>&end=<UTC>`: returns stored provider observations, WTR results, explicit coverage and provenance. **This is a planned route**, registered disabled in `serving.api_resource`, not an implemented HTTP endpoint.

The frontend must read from an authorized serving API, not query Postgres directly. No public hosted fallback, model backtest, weather station verification or live collection is enabled here.
