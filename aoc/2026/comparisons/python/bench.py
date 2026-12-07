#!/usr/bin/env python3
"""In-process benchmark harness for AoC 2026 Python solutions (Days 1-7)."""

from __future__ import annotations

import json
import sys
import time
from pathlib import Path

import day01
import day02
import day03
import day04
import day05
import day06
import day07

TASKS = [
    (1, 1, day01.part_one),
    (1, 2, day01.part_two),
    (2, 1, day02.part_one),
    (2, 2, day02.part_two),
    (3, 1, day03.part_one),
    (3, 2, day03.part_two),
    (4, 1, day04.part_one),
    (4, 2, day04.part_two),
    (5, 1, day05.part_one),
    (5, 2, day05.part_two),
    (6, 1, day06.part_one),
    (6, 2, day06.part_two),
    (7, 1, day07.part_one),
    (7, 2, day07.part_two),
]


def main() -> None:
    if len(sys.argv) != 3:
        raise SystemExit(f"usage: {sys.argv[0]} INPUT_DIR RUNS")
    input_dir = Path(sys.argv[1])
    runs = int(sys.argv[2])

    results = []
    for day, part, fn in TASKS:
        path = str(input_dir / f"Day{day:02d}" / "input.txt")
        ans = fn(path)
        _ = fn(path)  # second warmup

        times: list[float] = []
        for _ in range(runs):
            t0 = time.perf_counter_ns()
            _ = fn(path)
            t1 = time.perf_counter_ns()
            times.append((t1 - t0) / 1e6)
        times.sort()
        results.append(
            {
                "day": day,
                "part": part,
                "answer": str(ans),
                "min_ms": round(times[0], 4),
                "med_ms": round(times[runs // 2], 4),
            }
        )

    print(json.dumps({"lang": "Python", "results": results}))


if __name__ == "__main__":
    main()
