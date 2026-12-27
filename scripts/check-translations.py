#!/usr/bin/env python3
# pyright: standard
"""Fails when a string lacks a translation, or a build found text written in the code.

usage: scripts/check-translations.py [DerivedData]
Without DerivedData only the catalogs are checked.
"""
import json
import sys
from pathlib import Path

LANGUAGES = ("en", "ja")
ROOT = Path(__file__).resolve().parent.parent


def units(node):
    if isinstance(node, dict):
        if "stringUnit" in node:
            yield node["stringUnit"]
        for key, child in node.items():
            if key != "stringUnit":
                yield from units(child)


def catalog_problems(path):
    for key, entry in json.loads(path.read_text())["strings"].items():
        if entry.get("shouldTranslate") is False:
            continue
        for language in LANGUAGES:
            found = list(units(entry.get("localizations", {}).get(language, {})))
            done = all(u["state"] == "translated" and u["value"].strip() for u in found)
            if not found or not done:
                yield f"{path.relative_to(ROOT)}: '{key}' has no finished {language} text"


def literal_problems(derived_data):
    files = [
        path
        for path in derived_data.rglob("*.stringsdata")
        if path.stem != "GeneratedStringSymbols" and not path.stem.startswith("GeneratedStringSymbols_")
    ]
    if not files:
        yield f"{derived_data}: no .stringsdata, so build the app first"
    for path in files:
        data = json.loads(path.read_text())
        for entries in data.get("tables", {}).values():
            for entry in entries:
                yield f"{data.get('source', path.name)}: '{entry['key']}' belongs in a string catalog"


catalogs = [
    path
    for folder in ("App", "Share", "Packages")
    for path in (ROOT / folder).rglob("*.xcstrings")
    if ".build" not in path.parts
]
problems = [problem for path in catalogs for problem in catalog_problems(path)]
if not catalogs:
    problems.append("no string catalog found")
if len(sys.argv) > 1:
    problems += literal_problems(Path(sys.argv[1]))
print("\n".join(problems) or f"{len(catalogs)} catalogs are complete in {', '.join(LANGUAGES)}")
sys.exit(bool(problems))
