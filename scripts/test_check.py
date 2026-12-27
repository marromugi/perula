import os
import re
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
STEPS = {
    "translations": "scripts/check-translations.py ",
    "script-lint": "scripts/lint-scripts ",
    "script-tests": "python3 -m unittest discover --start-directory scripts --verbose",
    "swift-format": "swift format lint --strict --recursive --parallel App Packages Share Shared UITests scripts",
    "swift-test": "swift test --package-path Packages/Assistant",
    "client": "scripts/generate-client ",
    "server-install": "pnpm --dir Server install --frozen-lockfile",
    "server-check": "pnpm --dir Server check",
    "server-test": "pnpm --dir Server test",
    "server-build": "pnpm --dir Server exec cf build --mode staging",
    "server-dry-run": "pnpm --dir Server exec cf deploy --prebuilt --dry-run",
}
SWIFT_STEPS = ("swift-format", "swift-test", "client")
# Stands in for every tool: fails, or runs AFTER, when its command line fits the pattern it was given.
STUB = """#!/bin/bash
line="${0##*/} $*"
case $0 in *scripts/*) line="scripts/$line" ;; esac
if [ -n "$BREAK" ] && [[ $line == $BREAK ]]; then exit 1; fi
if [ -n "$DURING" ] && [[ $line == $DURING ]]; then eval "$AFTER"; fi
[ "$CI" = true ]
"""


class CheckTests(unittest.TestCase):
    def setUp(self) -> None:
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.repo = Path(folder.name, "repo")
        self.tools = Path(folder.name, "tools")
        for name in ("scripts", ".github/workflows", "Packages/Assistant/Sources/ServerAPI"):
            (self.repo / name).mkdir(parents=True)
        self.tools.mkdir()
        shutil.copy(ROOT / "scripts/check", self.repo / "scripts/check")
        shutil.copy(ROOT / ".github/workflows/swift.yml", self.repo / ".github/workflows/swift.yml")
        (self.repo / ".gitignore").write_text(".build/\n")
        stubs = [self.tools / name for name in ("swift", "pnpm", "python3", "node")]
        for stub in [
            *stubs,
            self.repo / "scripts/check-translations.py",
            self.repo / "scripts/generate-client",
            self.repo / "scripts/lint-scripts",
        ]:
            stub.write_text(STUB)
            stub.chmod(0o755)
        self.git("init", "--quiet")
        self.commit()

    def git(self, *command: str) -> str:
        done = subprocess.run(
            ["git", *command], cwd=self.repo, check=True, capture_output=True, text=True
        )
        return done.stdout.strip()

    def commit(self) -> None:
        self.git("add", "--all")
        self.git(
            "-c",
            "user.name=t",
            "-c",
            "user.email=t@example.com",
            "commit",
            "--quiet",
            "--message",
            "t",
        )

    def check(self, *names: str, **settings: str) -> tuple[int, list[str]]:
        env = {
            **os.environ,
            "PATH": f"{self.tools}:{os.environ['PATH']}",
            "BREAK": "",
            "DURING": "",
            "AFTER": "",
            **settings,
        }
        done = subprocess.run(
            [self.repo / "scripts/check", *names],
            cwd="/",
            check=False,
            env=env,
            capture_output=True,
            text=True,
        )
        return done.returncode, done.stdout.splitlines()

    def test_passes_every_step_and_names_the_commit(self) -> None:
        code, lines = self.check()
        self.assertEqual(code, 0)
        self.assertIn(self.git("rev-parse", "HEAD"), lines[0])
        self.assertEqual({line.split()[1] for line in lines if line.startswith("pass")}, set(STEPS))
        self.assertEqual(lines[-1], "All passed")

    def test_fails_when_any_one_step_fails(self) -> None:
        for step, command in STEPS.items():
            with self.subTest(step):
                code, lines = self.check(BREAK=command)
                self.assertEqual(code, 1)
                self.assertEqual(
                    [line.split()[1] for line in lines if line.startswith("FAIL")], [step]
                )
                self.assertEqual(lines[-1], "Some failed")
                self.assertTrue(any(line.split()[1] == "script-tests" for line in lines[1:]))

    def use_docker(self) -> None:
        """Leaves no Swift to be found, whatever this machine has."""
        (self.tools / "swift").rename(self.tools / "docker")
        for name in ("cat", "dirname", "git", "mkdir", "sed"):
            (self.tools / name).symlink_to(shutil.which(name) or name)

    def test_uses_the_image_of_the_workflow_where_there_is_no_swift(self) -> None:
        self.use_docker()
        found = re.search(r"container: (\S+)", (ROOT / ".github/workflows/swift.yml").read_text())
        assert found
        self.assertEqual(self.check("swift", PATH=str(self.tools))[0], 0)
        for step in SWIFT_STEPS:
            with self.subTest(step):
                command = f"docker run *{found[1]} {STEPS[step].strip()}"
                code, lines = self.check("swift", PATH=str(self.tools), BREAK=command)
                self.assertEqual(code, 1)
                self.assertEqual(
                    [line.split()[1] for line in lines if line.startswith("FAIL")], [step]
                )

    def test_does_not_start_when_docker_is_down(self) -> None:
        self.use_docker()
        self.assertEqual(self.check("swift", PATH=str(self.tools), BREAK="docker info"), (2, []))

    def test_fails_when_the_client_comes_out_different(self) -> None:
        written = "Packages/Assistant/Sources/ServerAPI/New.swift"
        code, lines = self.check(
            "swift", DURING=STEPS["client"], AFTER=f"echo new > {written}; exit 0"
        )
        self.assertEqual(code, 1)
        self.assertTrue(any(line.startswith("FAIL  client") for line in lines))

    def test_fails_when_the_commit_or_a_file_changes_on_the_way(self) -> None:
        commit = "git -c user.name=t -c user.email=t@example.com commit --quiet --allow-empty --message t; exit 0"
        for change in (commit, "echo new > new.txt; exit 0"):
            with self.subTest(change):
                code, lines = self.check("server", DURING=STEPS["server-build"], AFTER=change)
                self.assertEqual((code, lines[-1]), (1, "Some failed"))
                self.git("clean", "--force", "--quiet")

    def test_runs_only_what_is_named(self) -> None:
        code, lines = self.check("light")
        self.assertEqual(code, 0)
        self.assertEqual(
            [line.split()[1] for line in lines if line.startswith("pass")],
            ["translations", "script-lint", "script-tests"],
        )

    def test_does_not_start_on_what_is_not_committed(self) -> None:
        (self.repo / "new.txt").write_text("new")
        self.git("config", "status.showUntrackedFiles", "no")
        self.assertEqual(self.check("light"), (2, []))

    def test_does_not_start_when_git_cannot_read_the_tree(self) -> None:
        (self.repo / ".git/index").write_text("broken")
        self.assertEqual(self.check("light"), (2, []))

    def test_does_not_start_on_a_name_it_does_not_know(self) -> None:
        self.assertEqual(self.check("lihgt"), (2, []))


if __name__ == "__main__":
    unittest.main()
