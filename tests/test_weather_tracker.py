"""Offline Weather Tracker checks against the WTR-v1-pilot source model."""
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "models"))
from weather_tracker import score_weather


class WeatherTrackerTests(unittest.TestCase):
    def test_synthetic_fixture(self):
        value = score_weather({"temp_f": 72, "humidity": 50, "wind_mph": 4, "precip_mm": 0})
        self.assertEqual(value["formula"], "WTR-v1-pilot")
        self.assertAlmostEqual(value["metric_coverage"], .85)
        self.assertAlmostEqual(value["observed"], 5.0)
        self.assertAlmostEqual(value["adjusted"], 4.25)

    def test_missing_all(self):
        result = score_weather({})
        self.assertEqual(result["metric_coverage"], 0)
        self.assertIsNone(result["adjusted"])
        self.assertIsNone(result["observed"])

    def test_missing_gust_and_temperature_still_valid(self):
        result = score_weather({"humidity": 50, "wind_mph": 4, "precip_mm": 0})
        self.assertAlmostEqual(result["metric_coverage"], .6)
        self.assertAlmostEqual(result["adjusted"], 3)

    def test_invalid_weather(self):
        result = score_weather({"temp_f": -999, "humidity": 200, "wind_mph": -2, "precip_mm": -1, "gust_mph": None})
        self.assertEqual(result["metric_coverage"], 0)
        self.assertIsNone(result["adjusted"])

    def test_non_mapping_is_error(self):
        with self.assertRaises(TypeError):
            score_weather(None)

    def test_all_components_and_extreme_wind(self):
        result = score_weather({"temp_f": 72, "humidity": 50, "wind_mph": 30, "precip_mm": 0, "gust_mph": 8})
        self.assertAlmostEqual(result["metric_coverage"], 1)
        self.assertAlmostEqual(result["adjusted"], 2.0)


if __name__ == "__main__":
    unittest.main()
