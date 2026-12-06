"""Advent of Code 2026, Day 3 — Python comparison implementation."""

from __future__ import annotations

from pathlib import Path


def _groups(path: str) -> list[list[str]]:
    text = Path(path).read_text(encoding="utf-8")
    groups: list[list[str]] = []
    for block in text.split("\n\n"):
        rows = [line for line in block.split("\n") if line]
        if rows:
            groups.append(rows)
    return groups


def _cols(row: str) -> list[int]:
    cols: list[int] = []
    for c, ch in enumerate(row):
        if ch == "#":
            cols.append(c)
        elif ch != ".":
            raise ValueError("not_a_map_row")
    return cols


def _spots(rows: list[str]) -> list[tuple[int, int]]:
    return [(r, c) for r, row in enumerate(rows) for c in _cols(row)]


def _squares(rows: list[str]) -> int:
    trees = set(_spots(rows))
    count = 0
    for r, row in enumerate(rows):
        cs = _cols(row)
        for a in cs:
            for b in cs:
                if b > a and (r + b - a, a) in trees and (r + b - a, b) in trees:
                    count += 1
    return count


def _squares_turned(rows: list[str]) -> int:
    spots = _spots(rows)
    trees = set(spots)
    count = 0
    for r, c in spots:
        for r2, c2 in spots:
            if c2 > c and r2 >= r:
                down = r2 - r
                across = c2 - c
                if (r + across, c - down) in trees and (r + down + across, c + across - down) in trees:
                    count += 1
    return count


def part_one(path: str) -> int:
    return sum(_squares(rows) for rows in _groups(path))


def part_two(path: str) -> int:
    return sum(_squares_turned(rows) for rows in _groups(path))
