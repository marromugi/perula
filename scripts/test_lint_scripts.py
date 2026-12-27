import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

SCRIPTS = Path(__file__).resolve().parent
PYTHON = "#!/usr/bin/env python3\n"
FAULTS = {
    "a default shared by every call": ("new.py", "def f(x: list[int] = []) -> None:\n    x.append(1)\n", "B006"),
    "a rule broken without an ending": ("new", PYTHON + "try:\n    print()\nexcept:\n    print(1)\n", "E722"),
    "a format of its own": ("new.py", 'x = {  "a": 1}\n', "would be reformatted"),
    "a type left out": ("new", PYTHON + "def f(x):\n    print(x)\n", "reportMissingParameterType"),
    "sh": ("new", "#!/bin/sh\nrm $1\n", "SC2086"),
    "bash found by env": ("new", "#!/usr/bin/env bash\nrm $1\n", "SC2086"),
    "an ending alone": ("new.sh", "# shellcheck shell=sh\nrm $1\n", "SC2086"),
    "what one script is let off, in another": ("new", '#!/bin/sh\n. "$1"\n', "SC1090"),
    "the first line with an option": ("new", "#!/bin/sh -e\nrm $1\n", "SC2086"),
    "dash": ("new", "#!/bin/dash\nrm $1\n", "SC2086"),
    "python without its number": ("new", "#!/usr/bin/env python\n" + "def f(x):\n    print(x)\n", "reportMissingParameterType"),
    "a folder": ("sub/new.py", "def f(x):\n    print(x)\n", "reportMissingParameterType"),
    "any type": ("new.py", "from typing import Any\n\n\ndef f(x: Any) -> None:\n    print(x)\n", "ANN401"),
    "a wait that stops the rest": ("new.py", "import time\n\n\nasync def f() -> None:\n    time.sleep(1)\n", "ASYNC251"),
    "a cause dropped": ("new.py", "try:\n    print()\nexcept ValueError:\n    raise KeyError(1)\n", "B904"),
    "every failure caught": ("new.py", "try:\n    print()\nexcept Exception:\n    print(1)\n", "BLE001"),
    "a task nobody holds": ("new.py", "import asyncio\n\n\nasync def f() -> None:\n    asyncio.create_task(asyncio.sleep(1))\n", "RUF006"),
}  # fmt: skip


class LintScriptsTests(unittest.TestCase):
    def setUp(self) -> None:
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.scripts = Path(folder.name, "scripts")
        kept = shutil.ignore_patterns("client-generator", "__pycache__", ".ruff_cache")
        shutil.copytree(SCRIPTS, self.scripts, ignore=kept)
        build = SCRIPTS.parent / ".build"
        build.mkdir(exist_ok=True)
        Path(folder.name, ".build").symlink_to(build)
        subprocess.run(["git", "init", "--quiet"], cwd=folder.name, check=True)

    def lint(self, **settings: str) -> tuple[int, str]:
        subprocess.run(["git", "add", "."], cwd=self.scripts, check=True)
        done = subprocess.run(
            [self.scripts / "lint-scripts"],
            cwd="/",
            check=False,
            env={**os.environ, **settings},
            capture_output=True,
            text=True,
        )
        return done.returncode, done.stdout + done.stderr

    def test_passes_the_scripts_as_they_are(self) -> None:
        code, said = self.lint()
        self.assertEqual(code, 0, said)

    def test_fails_on_a_new_script_with_a_fault(self) -> None:
        for fault, (name, text, expected) in FAULTS.items():
            with self.subTest(fault):
                new = self.scripts / name
                new.parent.mkdir(exist_ok=True)
                new.write_text(text)
                code, said = self.lint()
                self.assertEqual(code, 1, said)
                self.assertIn(expected, said)
                new.unlink()

    def test_uses_its_own_tools_before_those_of_the_machine(self) -> None:
        machine = self.scripts.parent / "machine"
        machine.mkdir()
        for name in ("ruff", "shellcheck"):
            (machine / name).write_text("#!/bin/sh\nexit 1\n")
            (machine / name).chmod(0o755)
        code, said = self.lint(PATH=f"{machine}:{os.environ['PATH']}")
        self.assertEqual(code, 0, said)

    def test_fails_when_it_finds_nothing(self) -> None:
        for path in self.scripts.iterdir():
            if path.name != "lint-scripts":
                path.unlink()
        self.assertEqual(self.lint(), (1, "found no scripts to check\n"))


if __name__ == "__main__":
    unittest.main()
