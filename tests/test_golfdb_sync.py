"""Offline tests for GitHub catalog sync input validation."""
import sys
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "scripts"))
from golfdb_sync import dispatch_signal, migration_versions


class GolfDBSyncTests(unittest.TestCase):
    def test_external_signal(self):
        result = dispatch_signal(
            "repository_dispatch",
            {"client_payload": {"source_key": "pga_tourcast", "revision": "2026-R1"}},
        )
        self.assertEqual(result, ("pga_tourcast", "2026-R1"))

    def test_unknown_source_rejected(self):
        with self.assertRaises(ValueError):
            dispatch_signal("repository_dispatch", {
                "client_payload": {"source_key": "other-project", "revision": "1"}
            })

    def test_revision_rejects_newlines(self):
        with self.assertRaises(ValueError):
            dispatch_signal("workflow_dispatch", {
                "inputs": {"source_key": "neon", "revision": "abc\nsecret"}
            })

    def test_missing_revision_is_not_an_import(self):
        self.assertIsNone(dispatch_signal("repository_dispatch", {
            "client_payload": {"source_key": "google_drive"}
        }))

    def test_valid_migrations(self):
        with TemporaryDirectory() as temporary:
            path = Path(temporary)
            (path / "0001_first.sql").write_text("BEGIN;\nSELECT 1;\nCOMMIT;")
            (path / "0002_second.sql").write_text("BEGIN;\nSELECT 2;\nCOMMIT;")
            self.assertEqual(
                migration_versions(path), ["0001_first", "0002_second"]
            )

    def test_migration_gap_is_rejected(self):
        with TemporaryDirectory() as temporary:
            path = Path(temporary)
            (path / "0001_first.sql").write_text("BEGIN;\nSELECT 1;\nCOMMIT;")
            (path / "0003_third.sql").write_text("BEGIN;\nSELECT 3;\nCOMMIT;")
            with self.assertRaises(ValueError):
                migration_versions(path)


if __name__ == "__main__":
    unittest.main()
