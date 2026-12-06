"""Advent of Code 2026, Day 5 — Python comparison implementation."""

from __future__ import annotations

from pathlib import Path
from typing import Literal

Button = (
    tuple[Literal["append"], str]
    | tuple[Literal["times"], int]
    | tuple[Literal["over"], int]
    | tuple[Literal["swap"], str, str]
    | tuple[Literal["oct"]]
    | tuple[Literal["bksp"]]
)


def _octal(n: int) -> int:
    if n < 8:
        return n
    return _octal(n // 8) * 10 + n % 8


def _press(shown: int, button: Button) -> int:
    match button:
        case ("append", digits):
            return int(digits) if shown == 0 else int(f"{shown}{digits}")
        case ("times", by):
            return shown * by
        case ("over", by):
            return shown // by
        case ("swap", old, new):
            return int(str(shown).replace(old, new))
        case ("oct",):
            return _octal(shown)
        case ("bksp",):
            return shown // 10


def _parse_button(written: str) -> Button:
    name = written.replace("[", "").replace("]", "")
    if name == "oct":
        return ("oct",)
    if name == "bksp":
        return ("bksp",)
    if name.startswith("*"):
        return ("times", int(name[1:]))
    if name.startswith("/"):
        return ("over", int(name[1:]))
    parts = name.split("->")
    if len(parts) == 2:
        return ("swap", parts[0], parts[1])
    if len(parts) == 1:
        return ("append", parts[0])
    raise ValueError("not_a_button")


def _buttons(path: str) -> list[Button]:
    lines = [line for line in Path(path).read_text(encoding="utf-8").splitlines() if line]
    return [_parse_button(w) for line in lines for w in line.split(" ")]


def part_one(path: str) -> int:
    buttons = _buttons(path)
    reached: set[int] = {0}
    frontier: list[int] = [0]
    for _ in range(3):
        next_round = list({_press(n, b) for n in frontier for b in buttons})
        reached.update(next_round)
        frontier = next_round
    return sum(reached)


def part_two(path: str) -> int:
    buttons = _buttons(path)
    seen: set[int] = {0}
    fresh: list[int] = [0]
    while fresh:
        reached = set()
        for n in fresh:
            for b in buttons:
                p = _press(n, b)
                reached.add(n if p > 9999 else p)
        fresh = [n for n in reached if n not in seen]
        seen.update(fresh)
    return sum(seen)
