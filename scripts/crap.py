#!/usr/bin/env -S uv run --script
# /// script
# dependencies = ["lizard==1.26.2"]
# ///
"""Scores every Swift function: CRAP = CC^2 * (1 - coverage)^3 + CC. Worst first.

crapper, dryer and mutator do not read Swift, so this joins lizard's complexity with llvm-cov's line coverage.
Usage: scripts/crap.py coverage.lcov [threshold]
"""
import sys
from pathlib import Path

import lizard


def coverage(lcov: str) -> dict[str, dict[int, bool]]:
    files: dict[str, dict[int, bool]] = {}
    lines: dict[int, bool] = {}
    for row in Path(lcov).read_text().splitlines():
        if row.startswith("SF:"):
            lines = files.setdefault(str(Path(row[3:]).resolve()), {})
        elif row.startswith("DA:"):
            n, hits = row[3:].split(",")[:2]
            lines[int(n)] = lines.get(int(n), False) or int(hits) > 0
    return files


def main() -> int:
    threshold = float(sys.argv[2]) if len(sys.argv) > 2 else 10
    hit, rows = coverage(sys.argv[1]), []
    assert hit, "the coverage file is empty"
    for path in sorted(Path("Sources").rglob("*.swift")):
        lines = hit.get(str(path.resolve()), {})
        for f in lizard.analyze_file(str(path)).function_list:
            seen = [ok for n, ok in lines.items() if f.start_line <= n <= f.end_line]
            share = sum(seen) / len(seen) if seen else 0.0
            cc = f.cyclomatic_complexity
            rows.append((cc * cc * (1 - share) ** 3 + cc, cc, share, f"{path}:{f.start_line}", f.name))
    rows.sort(reverse=True)
    bad = [r for r in rows if r[0] > threshold]
    for crap, cc, share, where, name in bad:
        print(f"{crap:8.1f}  CC {cc:3}  {share:4.0%}  {where}  {name}")
    print(f"{len(bad)} of {len(rows)} functions are above CRAP {threshold:g}")
    return 2 if bad else 0


sys.exit(main())
