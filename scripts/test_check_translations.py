# pyright: standard
import json
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).with_name("check-translations.py")


def text(value, state="translated"):
    return {"stringUnit": {"state": state, "value": value}}


class CatalogCheck(unittest.TestCase):
    def check(self, localizations):
        """Runs the script in a project whose only catalog has one string."""
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            (root / "scripts").mkdir()
            (root / "App").mkdir()
            script = shutil.copy(SCRIPT, root / "scripts")
            catalog = {"strings": {"greeting": {"localizations": localizations}}}
            (root / "App" / "Test.xcstrings").write_text(json.dumps(catalog))
            return subprocess.run([sys.executable, script], capture_output=True, text=True, check=False)

    def assert_reports_japanese(self, localizations):
        done = self.check(localizations)
        self.assertEqual(done.returncode, 1, done.stderr)
        self.assertEqual(
            done.stdout, "App/Test.xcstrings: 'greeting' has no finished ja text\n", done.stderr)

    def test_complete_catalog_passes(self):
        done = self.check({"en": text("Hello"), "ja": text("Konnichiwa")})
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)

    def test_missing_translation_fails(self):
        self.assert_reports_japanese({"en": text("Hello")})

    def test_empty_translation_fails(self):
        for value in ("", "  "):
            with self.subTest(value=value):
                self.assert_reports_japanese({"en": text("Hello"), "ja": text(value)})

    def test_unfinished_translation_fails(self):
        for state in ("new", "needs_review"):
            with self.subTest(state=state):
                self.assert_reports_japanese(
                    {"en": text("Hello"), "ja": text("Konnichiwa", state=state)})


if __name__ == "__main__":
    unittest.main()
