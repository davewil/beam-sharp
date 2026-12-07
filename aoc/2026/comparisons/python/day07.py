"""Advent of Code 2026, Day 7 — Python comparison implementation.

The same method as the B# solution: every line is an equation over the places
it names, and all of them are solved together by Gauss-Jordan elimination in
whole numbers. A row is kept for the smallest name left in it, which is the
name B# keeps it for while a row holds 32 names or fewer (BEAM key order).
"""

from __future__ import annotations

from math import gcd
from pathlib import Path

Row = tuple[dict[str, int], int, int]


def _lines(path: str) -> list[str]:
    return [line for line in Path(path).read_text(encoding="utf-8").splitlines() if line]


def _numbers(text: str) -> tuple[int, int]:
    parts = text.split(",")
    if len(parts) != 2:
        raise ValueError("not_two_numbers")
    return int(parts[0]), int(parts[1])


def _equation(terms: list[tuple[str, int]], right: tuple[int, int]) -> Row:
    coeffs: dict[str, int] = {}
    for name, c in terms:
        coeffs[name] = coeffs.get(name, 0) + c
    return {n: c for n, c in coeffs.items() if c != 0}, right[0], right[1]


def _read(words: list[str]) -> Row:
    match words:
        case [name, "is", "at", place]:
            return _equation([(name, 1)], _numbers(place))
        case [name, "is", "between", a, "and", b]:
            return _equation([(name, 2), (a, -1), (b, -1)], (0, 0))
        case [name, "is", offset, "from", other]:
            return _equation([(name, 1), (other, -1)], _numbers(offset))
    raise ValueError("not_an_instruction")


def _simplest(row: Row) -> Row:
    c, x, y = row
    g = 0
    for v in (x, y, *c.values()):
        g = gcd(g, v)
    if g in (0, 1):
        return row
    return {k: v // g for k, v in c.items()}, x // g, y // g


def _cancel(row: Row, by: Row, n: str) -> Row:
    """`row` with `n` taken out of it by `by`: a·row − b·by, then simplest."""
    rc, rx, ry = row
    sc, sx, sy = by
    a = sc[n]
    b = rc[n]
    merged: dict[str, int] = {}
    for k in rc.keys() | sc.keys():
        v = a * rc.get(k, 0) - b * sc.get(k, 0)
        if v != 0:
            merged[k] = v
    return _simplest((merged, a * rx - b * sx, a * ry - b * sy))


def _solved(rows: list[Row]) -> dict[str, Row]:
    kept: dict[str, Row] = {}
    for row in rows:
        # Cancel every name out of the row that a row is already kept for.
        while (p := min((n for n in row[0] if n in kept), default=None)) is not None:
            row = _cancel(row, kept[p], p)
        coeffs, x, y = row
        n = min(coeffs, default=None)
        if n is None:
            if x != 0 or y != 0:
                raise ValueError(f"contradiction {x},{y}")
            continue
        for k, r in kept.items():
            if n in r[0]:
                kept[k] = _cancel(r, row, n)
        kept[n] = row
    return kept


def _whole(k: int, c: int) -> int:
    if k % c != 0:
        raise ValueError(f"not_whole {k}/{c}")
    return k // c


def _find(lines: list[str], name: str) -> tuple[int, int]:
    kept = _solved([_read(line.split(" ")) for line in lines])
    row = kept.get(name)
    if row is None or len(row[0]) != 1:
        raise ValueError(f"cannot_place {name}")
    coeffs, x, y = row
    return _whole(x, coeffs[name]), _whole(y, coeffs[name])


def _written(place: tuple[int, int]) -> str:
    return f"{place[0]},{place[1]}"


def part_one(path: str) -> str:
    return _written(_find(_lines(path), "SHOVEL"))


def part_two(path: str) -> str:
    return _written(_find(_lines(path), "X"))
