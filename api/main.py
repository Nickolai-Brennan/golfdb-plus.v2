"""Read-only GolfDB+ API v1. Run with uvicorn api.main:app."""
import os
from datetime import datetime, timezone
from uuid import UUID
from fastapi import FastAPI, HTTPException, Query
import psycopg
from psycopg.rows import dict_row

app = FastAPI(title="GolfDB+ read API", version="1.0.0")
# Static SQL allowlist; no user-controlled identifiers.
QUERIES = {
    "players": ("reference.player", "SELECT player_id,pga_player_id,player_name FROM reference.player ORDER BY player_id LIMIT %s OFFSET %s"),
    "events": ("reference.event", "SELECT event_id,tour_code,season,pga_event_id,event_name FROM reference.event ORDER BY event_id LIMIT %s OFFSET %s"),
    "shots": ("shot_tracking.shot", "SELECT shot_id,hole_id,shot_number,shot_type,distance_yards,source_file_id FROM shot_tracking.shot ORDER BY shot_id LIMIT %s OFFSET %s"),
}

@app.get("/v1/{resource}")
def read_resource(resource: str, limit: int = Query(100, ge=1, le=500), offset: int = Query(0, ge=0)):
    if resource not in QUERIES:
        raise HTTPException(404, "Unknown resource")
    dataset, sql = QUERIES[resource]
    try:
        with psycopg.connect(os.environ["GOLFDB_READ_DATABASE_URL"], row_factory=dict_row,
                             connect_timeout=5, options="-c default_transaction_read_only=on -c statement_timeout=5000") as conn:
            with conn.cursor() as cur:
                cur.execute(sql, (limit, offset))
                rows = cur.fetchall()
    except (psycopg.Error, KeyError):
        raise HTTPException(503, "Data source unavailable") from None
    # Query time is not source acquisition time; do not invent source freshness.
    return {"data": rows if rows else None,
            "source": {"system": "golfdb_plus", "dataset": dataset, "revision": None},
            "as_of": None, "coverage": {"observed": len(rows), "expected": None, "unit": "records"},
            "model_version": None, "status": "partial" if rows else "unavailable", "errors": []}
