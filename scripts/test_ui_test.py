import tempfile
import unittest
from importlib.machinery import SourceFileLoader
from pathlib import Path
from types import ModuleType
from typing import Any

ui: Any = ModuleType("ui_test")
ui.__file__ = str(Path(__file__).with_name("ui-test"))
SourceFileLoader("ui_test", ui.__file__).exec_module(ui)


class Choosing(unittest.TestCase):
    every = ("ATests/testOne", "ATests/testTwo", "BTests/testOne")

    def test_reads_the_tests_from_the_sources(self) -> None:
        with tempfile.TemporaryDirectory() as folder:
            Path(folder, "A.swift").write_text(
                "@MainActor final class ATests: XCTestCase {\n"
                "  private func testless() {}\n"
                "  func testOne() throws {\n  }\n"
                "  func testTwo() async throws {\n  }\n}\n"
            )
            Path(folder, "Stub.swift").write_text("final class Stub: Sendable {\n}\n")
            self.assertEqual(ui.written(Path(folder)), ["ATests/testOne", "ATests/testTwo"])

    def test_takes_a_class_or_a_test_once(self) -> None:
        names = ["BTests/testOne", "ATests", "ATests/testTwo"]
        self.assertEqual(ui.chosen(list(self.every), names), list(self.every))

    def test_refuses_a_name_that_is_gone(self) -> None:
        with self.assertRaisesRegex(ValueError, "CTests"):
            ui.chosen(list(self.every), ["CTests"])

    def test_the_basics_are_there(self) -> None:
        every = ui.written(ui.ROOT / "UITests")
        self.assertEqual(set(ui.chosen(every, ui.BASICS)), set(ui.BASICS))


class Sharing(unittest.TestCase):
    def test_the_longest_does_not_wait_for_others(self) -> None:
        seconds = {"a": 10.0, "b": 9.0, "c": 5.0, "d": 4.0, "e": 3.0}
        piles = ui.shared(list("edcba"), seconds, 2)
        self.assertEqual(sorted("".join(piles[0] + piles[1])), list("abcde"))
        self.assertLessEqual(max(sum(seconds[test] for test in pile) for pile in piles), 17)

    def test_no_simulator_is_left_without_a_test(self) -> None:
        self.assertEqual(ui.shared(["a"], {}, 3), [["a"]])


class Holding(unittest.TestCase):
    def test_two_runs_never_hold_the_same_simulator(self) -> None:
        with tempfile.TemporaryDirectory() as folder:
            shelf = Path(folder, "shelf")
            first = ui.held(shelf, "iPhone 17", 2)
            second = ui.held(shelf, "iPhone 17", 1)
            first[0][1].close()
            third = ui.held(shelf, "iPhone 17", 1)
            names = [[name for name, _ in taken] for taken in (first, second, third)]
            for _, lock in [*first, *second, *third]:
                lock.close()
        self.assertEqual(names[2], [names[0][0]])
        self.assertEqual(len({*names[0], *names[1]}), 3)


class Reading(unittest.TestCase):
    def test_reads_each_result(self) -> None:
        case = {
            "nodeType": "Test Case",
            "name": "testOne()",
            "nodeIdentifier": "ATests/testOne()",
            "result": "Failed",
            "durationInSeconds": 12.5,
            "children": [{"nodeType": "Failure Message", "name": "A.swift:3: gone"}],
        }
        suite = {"nodeType": "Test Suite", "name": "ATests", "children": [case]}
        whole = {"testNodes": [{"nodeType": "Test Plan", "children": [suite]}], "devices": []}
        self.assertEqual(
            ui.results(whole), {"ATests/testOne": ("Failed", 12.5, ["A.swift:3: gone"])}
        )


if __name__ == "__main__":
    unittest.main()
