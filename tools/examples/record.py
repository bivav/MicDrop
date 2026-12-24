#!/usr/bin/env python3
"""Fills in the results of new shared examples, and lists the ones that changed.

    tools/examples/record.py            fills in cases without an "out"
    tools/examples/record.py --all      also replaces results that changed on purpose

The results come from the Swift core. Read every line it prints: a wrong result that is recorded becomes the rule.
"""
import json
import os
import pathlib
import subprocess
import sys
import tempfile

ROOT = pathlib.Path(__file__).resolve().parents[2]


def text(document):
    """One case per line, so a change shows as one changed line."""
    cases = ",\n".join("    " + json.dumps(case, ensure_ascii=False) for case in document["cases"])
    return f'{{\n  "about": {json.dumps(document["about"], ensure_ascii=False)},\n  "cases": [\n{cases}\n  ]\n}}\n'


def main():
    replace = "--all" in sys.argv
    with tempfile.TemporaryDirectory() as folder:
        out = pathlib.Path(folder) / "results.json"
        subprocess.run(["swift", "test", "--package-path", str(ROOT / "core/swift"), "--filter", "SharedExamplesTests"],
                       env={**os.environ, "EXAMPLES_OUT": str(out)}, stdout=subprocess.DEVNULL, check=False)
        if not out.exists():
            sys.exit("The Swift core didn't build. Run: swift test --package-path core/swift")
        results = json.loads(out.read_text(encoding="utf-8"))
    for path in sorted((ROOT / "shared/examples").glob("*.json")):
        document = json.loads(path.read_text(encoding="utf-8"))
        for case, result in zip(document["cases"], results[path.stem], strict=True):
            is_new = "out" not in case
            if is_new or (replace and result["differs"]):
                print(f"{path.stem}: {case['call']} {json.dumps(case['in'], ensure_ascii=False)[:160]}\n"
                      f"    → {json.dumps(result['out'], ensure_ascii=False)[:300]}")
                case["out"] = result["out"]
            elif result["differs"]:
                print(f"CHANGED {path.stem}: {case['call']} {json.dumps(case['in'], ensure_ascii=False)[:160]}\n"
                      f"    was {json.dumps(case['out'], ensure_ascii=False)[:300]}\n"
                      f"    now {json.dumps(result['out'], ensure_ascii=False)[:300]}")
        path.write_text(text(document), encoding="utf-8")


if __name__ == "__main__":
    main()
