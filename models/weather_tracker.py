"""Read-only Weather Tracker model adapter for the GolfDB+ model catalog.

The canonical WTR-v1-pilot implementation lives in models-metrics/models/weather.
This file preserves its exact piecewise thresholds while avoiding network calls.
No weather-provider access, database write, or implicit data collection occurs.
"""
from __future__ import annotations

import math
from typing import Mapping

MODEL_KEY = "weather_tracker"
MODEL_VERSION = "WTR-v1-pilot"
WEIGHTS = {"temp_f": 0.25, "humidity": 0.10, "wind_mph": 0.30, "precip_mm": 0.20, "gust_mph": 0.15}


def _number(value: object) -> float | None:
    """Treat null, non-finite and source missing sentinels as missing."""
    if value is None or isinstance(value, bool):
        return None
    try:
        result = float(value)
    except (TypeError, ValueError, OverflowError):
        return None
    return result if math.isfinite(result) and result not in (-999.0, -9999.0) else None


def score_weather(values: Mapping[str, object]) -> dict[str, object]:
    """Return the versioned weighted score with explicit observed-data coverage."""
    if not isinstance(values, Mapping):
        raise TypeError("Weather observation must be a mapping")

    t, h, w, p, g = (_number(values.get(field)) for field in WEIGHTS)
    scores = {
        "temp_f": None if t is None else 5 if 65 <= t <= 80 else 3 if 60 <= t <= 85 else 0 if 50 <= t <= 90 else -3 if 40 <= t <= 95 else -5,
        "humidity": None if h is None or not 0 <= h <= 100 else 5 if 35 <= h <= 60 else 3 if 25 <= h <= 75 else 0 if 15 <= h <= 85 else -3,
        "wind_mph": None if w is None or w < 0 else 5 if w <= 5 else 3 if w <= 10 else 0 if w <= 15 else -2 if w <= 20 else -4 if w <= 25 else -5,
        "precip_mm": None if p is None or p < 0 else 5 if p == 0 else 2 if p <= .1 else -1 if p <= 2.5 else -3 if p <= 7.5 else -5,
        "gust_mph": None if g is None or g < 0 else 5 if g <= 10 else 3 if g <= 15 else 0 if g <= 20 else -3 if g <= 30 else -5,
    }
    coverage = sum(WEIGHTS[k] for k, value in scores.items() if value is not None)
    weighted = sum(WEIGHTS[k] * value for k, value in scores.items() if value is not None)
    return {
        "model_key": MODEL_KEY,
        "formula": MODEL_VERSION,
        "metric_coverage": coverage,
        "observed": weighted / coverage if coverage else None,
        "adjusted": weighted if coverage >= 0.5 else None,
    }
