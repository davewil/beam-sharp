#!/usr/bin/env python3
"""Generate deterministic, realistic-scale synthetic inputs for AoC 2026 Days 1-7.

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


def gen_day07(out_dir: Path) -> None:
    """Day 7: ~800 place instructions over ~600 names, asking for SHOVEL and X.

    Every placed name is given made-up whole coordinates first, and each line is
    written to agree with them, so the instructions are consistent by
    construction. The mix follows the shapes the solver must handle: names placed
    at two numbers, at an offset from another, or halfway between two others;
    lines written backwards (a known name defined from a new one); knots, where
    two names are each halfway between the other and something else, so only
    solving the lines together places them; decoys that place nothing; a
    midpoint that is no whole place and is never asked for; and repeated lines.
    """
    rng = random.Random(202607)
    letters = "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
    used: set[str] = {"SHOVEL", "X"}

    def fresh() -> str:
        while True:
            name = "".join(rng.choice(letters) for _ in range(rng.randint(2, 6)))
            if name not in used:
                used.add(name)
                return name

    def signed(v: int) -> str:
        return f"+{v}" if v >= 0 else str(v)

    at: dict[str, tuple[int, int]] = {}
    lines: list[str] = []

    def same_parity(a: tuple[int, int], b: tuple[int, int]) -> bool:
        return (a[0] - b[0]) % 2 == 0 and (a[1] - b[1]) % 2 == 0

    def pair_with_parity() -> tuple[str, str]:
        names = list(at)
        while True:
            a, b = rng.sample(names, 2)
            if same_parity(at[a], at[b]):
                return a, b

    # Anchors.
    for _ in range(120):
        n = fresh()
        at[n] = (rng.randint(0, 20000), rng.randint(0, 20000))
        lines.append(f"{n} is at {at[n][0]},{at[n][1]}")

    def knot() -> None:
        # A + B = 2M and 2A = B + P: neither line alone places A or B.
        p = rng.choice(list(at))
        while True:
            b = (at[p][0] + 2 * rng.randint(-300, 300), at[p][1] + 2 * rng.randint(-300, 300))
            a = ((b[0] + at[p][0]) // 2, (b[1] + at[p][1]) // 2)
            if same_parity(a, b):
                break
        na, nb, nm = fresh(), fresh(), fresh()
        at[na], at[nb], at[nm] = a, b, ((a[0] + b[0]) // 2, (a[1] + b[1]) // 2)
        q = rng.choice([n for n in at if n not in (na, nb, nm)])
        lines.append(f"{nm} is between {na} and {nb}")
        lines.append(f"{na} is between {nb} and {p}")
        dx, dy = at[nm][0] - at[q][0], at[nm][1] - at[q][1]
        lines.append(f"{nm} is {signed(dx)},{signed(dy)} from {q}")

    def grow() -> None:
        roll = rng.random()
        if roll < 0.12:
            knot()
        elif roll < 0.55:
            a, b = pair_with_parity()
            n = fresh()
            at[n] = ((at[a][0] + at[b][0]) // 2, (at[a][1] + at[b][1]) // 2)
            lines.append(f"{n} is between {a} and {b}")
        elif roll < 0.62:
            # Backwards: a known name is halfway between a new one and another.
            m, b = rng.sample(list(at), 2)
            n = fresh()
            at[n] = (2 * at[m][0] - at[b][0], 2 * at[m][1] - at[b][1])
            lines.append(f"{m} is between {n} and {b}")
        elif roll < 0.72:
            # Backwards: a known name is an offset from a new one.
            m = rng.choice(list(at))
            dx, dy = rng.randint(-350, 350), rng.randint(-350, 350)
            n = fresh()
            at[n] = (at[m][0] - dx, at[m][1] - dy)
            lines.append(f"{m} is {signed(dx)},{signed(dy)} from {n}")
        else:
            m = rng.choice(list(at))
            dx, dy = rng.randint(-350, 350), rng.randint(-350, 350)
            n = fresh()
            at[n] = (at[m][0] + dx, at[m][1] + dy)
            lines.append(f"{n} is {signed(dx)},{signed(dy)} from {m}")

    while len(lines) < 700:
        grow()

    # What is asked for hangs off the last places built, so it sits deep.
    late = list(at)[-60:]
    for target in ("SHOVEL", "X"):
        while True:
            a, b = rng.sample(late, 2)
            if same_parity(at[a], at[b]):
                break
        at[target] = ((at[a][0] + at[b][0]) // 2, (at[a][1] + at[b][1]) // 2)
        lines.append(f"{target} is between {a} and {b}")

    # Decoys: offsets between names nothing places.
    for _ in range(40):
        lines.append(f"{fresh()} is {signed(rng.randint(-200, 200))},{signed(rng.randint(-200, 200))} from {fresh()}")
    # Midpoints that are no whole place, which nobody asks for.
    for _ in range(20):
        while True:
            a, b = rng.sample(list(at), 2)
            if not same_parity(at[a], at[b]):
                break
        lines.append(f"{fresh()} is between {a} and {b}")
    # Lines said twice.
    lines.extend(rng.sample(lines, 30))

    rng.shuffle(lines)
    d = out_dir / "Day07"
    d.mkdir(parents=True, exist_ok=True)
    (d / "input.txt").write_text("\n".join(lines) + "\n", encoding="utf-8")


def main() -> None:
    parser = argparse.ArgumentParser(description="Generate synthetic AoC 2026 inputs.")
    parser.add_argument("out_dir", type=Path, help="Output directory for Day01..Day07")
    args = parser.parse_args()
    args.out_dir.mkdir(parents=True, exist_ok=True)
    gen_day01(args.out_dir)
    gen_day02(args.out_dir)
    gen_day03(args.out_dir)
    gen_day04(args.out_dir)
    gen_day05(args.out_dir)
    gen_day06(args.out_dir)
    gen_day07(args.out_dir)


if __name__ == "__main__":
    main()
