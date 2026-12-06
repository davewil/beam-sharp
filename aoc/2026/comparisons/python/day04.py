"""Advent of Code 2026, Day 4 — Python comparison implementation."""

from __future__ import annotations

from pathlib import Path

_COLOUR = {"r": 0, "o": 1, "y": 2, "g": 3, "b": 4, "v": 5}


def _readable(barcode: str) -> list[tuple[int, int]]:
    marks: list[int] = []
    for ch in barcode:
        if ch == "\n":
            continue
        if ch == "?":
            marks.append(-1)
        elif ch in _COLOUR:
            marks.append(_COLOUR[ch])
        else:
            raise ValueError("not_a_barcode")
    return [(at, colour) for at, colour in enumerate(marks) if colour >= 0]


def _shortest(readable: list[tuple[int, int]]) -> int:
    count = 1
    while True:
        asked = len({(at % count, colour) for at, colour in readable})
        used = len({at % count for at, _ in readable})
        if asked == used:
            return count
        count += 1


def part_one(path: str) -> int:
    lines = [line for line in Path(path).read_text(encoding="utf-8").splitlines() if line]
    return sum(_shortest(_readable(line)) for line in lines)


def part_two(path: str) -> int:
    return _shortest(_readable(Path(path).read_text(encoding="utf-8")))
