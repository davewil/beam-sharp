"""Advent of Code 2026, Day 1 — Python comparison implementation."""

from __future__ import annotations

from collections import Counter
from pathlib import Path


def _by_count(path: str) -> list[tuple[int, int]]:
    ids = [int(line) for line in Path(path).read_text(encoding="utf-8").splitlines() if line]
    tally = Counter(ids)
    return sorted(tally.items(), key=lambda pair: (pair[1], pair[0]))


def _product_of_first_three(ranked: list[tuple[int, int]]) -> int:
    if len(ranked) < 3:
        raise ValueError("fewer_than_three_ids")
    return ranked[0][0] * ranked[1][0] * ranked[2][0]


def part_one(path: str) -> int:
    return _product_of_first_three(list(reversed(_by_count(path))))


def part_two(path: str) -> int:
    return _product_of_first_three(_by_count(path))
