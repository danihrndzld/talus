#!/usr/bin/env python3
"""Changes one operator at a time and reports the changes that no test notices.

mutator does not read Swift. Run this in a separate worktree: it edits files, and restores each one.
Usage: scripts/mutate.py "CoreTests|ReaderTests" 40 Sources/TalusCore/Formats/*.swift
"""
import random
import re
import subprocess
import sys
from pathlib import Path

SWAPS = [
    (r" < ", " <= "), (r" <= ", " < "), (r" > ", " >= "), (r" >= ", " > "), (r" == ", " != "), (r" != ", " == "),
    (r" && ", " || "), (r" \|\| ", " && "), (r" \+ ", " - "), (r" - ", " + "), (r" \* ", " / "),
    (r"\btrue\b", "false"), (r"\bfalse\b", "true"), (r"\.\.<", "..."),
]


def sites(path: Path) -> list[tuple[Path, int, int, int, str]]:
    found = []
    for n, line in enumerate(path.read_text().splitlines()):
        code = re.sub(r"//.*", "", line)
        for pattern, new in SWAPS:
            for m in re.finditer(pattern, code):
                if code[: m.start()].count('"') % 2 == 0:
                    found.append((path, n, m.start(), m.end(), new))
    return found


def run(*cmd: str) -> bool:
    try:
        return subprocess.run(cmd, capture_output=True, timeout=60).returncode == 0
    except subprocess.TimeoutExpired:
        return False


def main() -> None:
    tests, limit, files = sys.argv[1], int(sys.argv[2]), [Path(f) for f in sys.argv[3:]]
    test = ("swift", "test", "--skip-build", "--filter", tests)
    assert run("swift", "build", "--build-tests") and run(*test), "the tests must pass before anything changes"
    every = [s for f in files for s in sites(f)]
    chosen = sorted(random.Random(1).sample(every, min(limit, len(every))), key=lambda s: (str(s[0]), s[1]))
    killed = invalid = 0
    for path, n, a, b, new in chosen:
        original = path.read_text()
        lines = original.splitlines(keepends=True)
        lines[n] = lines[n][:a] + new + lines[n][b:]
        try:
            path.write_text("".join(lines))
            if not run("swift", "build", "--build-tests"):
                invalid += 1
            elif run(*test):
                print(f"SURVIVED {path}:{n + 1}  {lines[n].strip()}", flush=True)
            else:
                killed += 1
        finally:
            path.write_text(original)
    print(f"{killed} killed of {len(chosen) - invalid} valid changes, {len(every)} possible, {invalid} did not compile")


main()
