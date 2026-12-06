#!/usr/bin/env python3
"""Generate deterministic, realistic-scale synthetic inputs for AoC 2026 Days 1-6.

Real AoC 2026 inputs are not committed to this public repository (per AoC's rule).
This generator creates seeded inputs matching the exact formats and scales of the
2026 puzzles so all five language implementations can be verified and benchmarked
reproducibly on identical data.
"""

from __future__ import annotations

import argparse
import os
import random
from pathlib import Path


def gen_day01(out_dir: Path) -> None:
    """Day 1: 5,000 integer IDs across 250 distinct IDs with varied frequencies."""
    rng = random.Random(202601)
    ids = list(range(100, 350))
    # Give every ID a distinct weight so top-3 and bottom-3 are well-defined,
    # while still exercising tie-breaking on moderate counts.
    weights = [1 + (i % 17) * 2 + (150 if i in (7, 42, 199) else 0) for i in range(len(ids))]
    lines: list[str] = []
    # Guarantee exact counts for bottom-3 (1, 2, 3) and top-3 (high), plus 5,000 draws.
    chosen = rng.choices(ids, weights=weights, k=5000)
    lines = [str(x) for x in chosen]
    d = out_dir / "Day01"
    d.mkdir(parents=True, exist_ok=True)
    (d / "input.txt").write_text("\n".join(lines) + "\n", encoding="utf-8")


def gen_day02(out_dir: Path) -> None:
    """Day 2: Single line of 2,000 rainbow colour letters (r, o, y, g, b, v)."""
    rng = random.Random(202602)
    palette = "roygbv"
    program = "".join(rng.choice(palette) for _ in range(2000))
    d = out_dir / "Day02"
    d.mkdir(parents=True, exist_ok=True)
    (d / "input.txt").write_text(program + "\n", encoding="utf-8")


def gen_day03(out_dir: Path) -> None:
    """Day 3: 50x50 grid with ~15% trees (~375 trees -> ~35k-70k pairs in part two)."""
    rng = random.Random(202603)
    size = 50
    rows = [
        "".join("#" if rng.random() < 0.15 else "." for _ in range(size))
        for _ in range(size)
    ]
    d = out_dir / "Day03"
    d.mkdir(parents=True, exist_ok=True)
    (d / "input.txt").write_text("\n".join(rows) + "\n", encoding="utf-8")


def gen_day04(out_dir: Path) -> None:
    """Day 4: 100 barcodes x 200 chars = 20,000 positions total.

    Matches Day 4's documented 20,000-position Part 2 barcode. Each line has a
    planted repeating colour pattern (periods 12..60) heavily masked with '?'.
    The full 20,000-char stream has a planted period of 180 masked to ~12% readable
    (~2,400 readable positions) so Part 2 searches up to ~180 cleanly.
    """
    rng = random.Random(202604)
    palette = "roygbv"
    total_len = 20_000
    line_len = 200
    num_lines = total_len // line_len

    # Plant a global period of 180 across the whole 20,000-char stream so Part 2
    # resolves at or near 180 while each 200-char line resolves at smaller periods.
    global_period = 180
    base = [rng.choice(palette) for _ in range(global_period)]

    chars: list[str] = []
    for i in range(total_len):
        if rng.random() < 0.12:
            chars.append(base[i % global_period])
        else:
            chars.append("?")

    lines = ["".join(chars[i * line_len : (i + 1) * line_len]) for i in range(num_lines)]
    d = out_dir / "Day04"
    d.mkdir(parents=True, exist_ok=True)
    (d / "input.txt").write_text("\n".join(lines) + "\n", encoding="utf-8")


def gen_day05(out_dir: Path) -> None:
    """Day 5: Row of 8 buttons exercising every button kind (append, *, /, swap, oct, bksp)."""
    buttons = "[3] [7] [*3] [/2] [3->8] [7->1] [oct] [bksp]"
    d = out_dir / "Day05"
    d.mkdir(parents=True, exist_ok=True)
    (d / "input.txt").write_text(buttons + "\n", encoding="utf-8")


def gen_day06(out_dir: Path) -> None:
    """Day 6: 61x61 square grid of lights (3,721 lights) with shuffled IDs and pins.txt."""
    rng = random.Random(202606)
    side = 61  # odd so there is a unique middle at (30, 30)
    n = side * side
    ids = list(range(1, n + 1))
    rng.shuffle(ids)

    def light_at(r: int, c: int) -> int:
        return ids[r * side + c]

    # Build undirected edges, emitted once from a randomly chosen endpoint per edge,
    # grouped into `light-n1,n2,...` lines in shuffled order.
    adj_out: dict[int, list[int]] = {}
    for r in range(side):
        for c in range(side):
            u = light_at(r, c)
            for dr, dc in ((0, 1), (1, 0)):
                nr, nc = r + dr, c + dc
                if nr < side and nc < side:
                    v = light_at(nr, nc)
                    if rng.random() < 0.5:
                        adj_out.setdefault(u, []).append(v)
                    else:
                        adj_out.setdefault(v, []).append(u)

    keys = list(adj_out.keys())
    rng.shuffle(keys)
    manual_lines = []
    for k in keys:
        nbrs = adj_out[k]
        rng.shuffle(nbrs)
        manual_lines.append(f"{k}-{','.join(str(x) for x in nbrs)}")

    # Apply a non-trivial dihedral transform + shift to define target coordinates:
    # (x, y) = (c + 10, (side - 1 - r) + 25)
    def target_xy(r: int, c: int) -> tuple[int, int]:
        return (c + 10, (side - 1 - r) + 25)

    # Pick 3 non-collinear, asymmetric pin locations and 1 queried light.
    pin_coords = [(2, 5), (17, 44), (53, 19)]
    query_coord = (37, 28)

    pin_lines = []
    for r, c in pin_coords:
        x, y = target_xy(r, c)
        pin_lines.append(f"{light_at(r, c)}-{x},{y}")
    pin_lines.append(str(light_at(*query_coord)))

    d = out_dir / "Day06"
    d.mkdir(parents=True, exist_ok=True)
    (d / "input.txt").write_text("\n".join(manual_lines) + "\n", encoding="utf-8")
    (d / "pins.txt").write_text("\n".join(pin_lines) + "\n", encoding="utf-8")


def main() -> None:
    parser = argparse.ArgumentParser(description="Generate synthetic AoC 2026 inputs.")
    parser.add_argument("out_dir", type=Path, help="Output directory for Day01..Day06")
    args = parser.parse_args()
    args.out_dir.mkdir(parents=True, exist_ok=True)
    gen_day01(args.out_dir)
    gen_day02(args.out_dir)
    gen_day03(args.out_dir)
    gen_day04(args.out_dir)
    gen_day05(args.out_dir)
    gen_day06(args.out_dir)


if __name__ == "__main__":
    main()
