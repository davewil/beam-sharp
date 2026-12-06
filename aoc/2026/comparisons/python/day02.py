"""Advent of Code 2026, Day 2 — Python comparison implementation."""

from __future__ import annotations

from pathlib import Path

_COLOUR = {"r": 0, "o": 1, "y": 2, "g": 3, "b": 4, "v": 5}


def _colours(program: str) -> list[int]:
    try:
        return [_COLOUR[ch] for ch in program]
    except KeyError as exc:
        raise ValueError("not_a_colour") from exc


def _walk(colours: list[int]) -> int:
    at = 0
    total = 0
    for to in colours:
        total += (to - at + 5) % 6 + 1
        at = to
    return total


def _best_order(colours: list[int]) -> list[int]:
    return sorted(colours, key=lambda c: (6 - c) % 6)


def _lines(path: str) -> list[str]:
    return [line for line in Path(path).read_text(encoding="utf-8").splitlines() if line]


def part_one(path: str) -> int:
    return sum(_walk(_colours(line)) for line in _lines(path))


def part_two(path: str) -> int:
    return sum(_walk(_best_order(_colours(line))) for line in _lines(path))
