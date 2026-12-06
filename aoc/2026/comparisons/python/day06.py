"""Advent of Code 2026, Day 6 — Python comparison implementation."""

from __future__ import annotations

from pathlib import Path

Way = tuple[int, int, int, int, int, int]

_TURNS: list[tuple[int, int, int, int]] = [
    (1, 0, 0, 1),
    (1, 0, 0, -1),
    (-1, 0, 0, 1),
    (-1, 0, 0, -1),
    (0, 1, 1, 0),
    (0, 1, -1, 0),
    (0, -1, 1, 0),
    (0, -1, -1, 0),
]


def _lines(path: str) -> list[str]:
    return [line for line in Path(path).read_text(encoding="utf-8").splitlines() if line]


def _wired(path: str) -> dict[int, list[int]]:
    ends: set[tuple[int, int]] = set()
    for line in _lines(path):
        sides = line.split("-")
        if len(sides) != 2:
            raise ValueError("not_a_manual_line")
        a = int(sides[0])
        for other in sides[1].split(","):
            b = int(other)
            ends.add((a, b))
            ends.add((b, a))
    wired: dict[int, list[int]] = {}
    for light, other in ends:
        wired.setdefault(light, []).append(other)
    return wired


def part_one(path: str) -> int:
    wired = _wired(path)
    lights = list(wired.keys())
    while len(lights) > 1:
        left = set(lights)
        lights = [
            light
            for light in lights
            if len(wired[light]) == 4 and all(n in left for n in wired[light])
        ]
    if len(lights) != 1:
        raise ValueError("no_middle")
    return lights[0]


def _far(wired: dict[int, list[int]], start: int) -> dict[int, int]:
    far: dict[int, int] = {start: 0}
    edge = [start]
    wires = 1
    while edge:
        nxt = list({other for light in edge for other in wired[light] if other not in far})
        for light in nxt:
            far[light] = wires
        edge = nxt
        wires += 1
    return far


def _laid(wired: dict[int, list[int]]) -> dict[int, tuple[int, int]]:
    corners = [light for light, beside in wired.items() if len(beside) == 2]
    if len(corners) < 2:
        raise ValueError("no_corners")
    first, *others = corners
    far = _far(wired, first)
    nearest = sorted(others, key=lambda c: far[c])[0]
    other = _far(wired, nearest)
    side = far[nearest]
    return {
        light: ((s + other[light] - side) // 2, (s - other[light] + side) // 2)
        for light, s in far.items()
    }


def _move(way: Way, at: tuple[int, int]) -> tuple[int, int]:
    a, b, c, d, right, down = way
    row, col = at
    return (a * row + b * col + right, c * row + d * col + down)


def part_two(path: str) -> str:
    pinned_path = path.replace("input.txt", "pins.txt")
    sides = [line.split("-") for line in _lines(pinned_path)]
    pins: list[tuple[int, tuple[int, int]]] = []
    asked_list: list[int] = []
    for parts in sides:
        if len(parts) == 2:
            xy = parts[1].split(",")
            pins.append((int(parts[0]), (int(xy[0]), int(xy[1]))))
        elif len(parts) == 1:
            asked_list.append(int(parts[0]))
    if len(asked_list) != 1 or not pins:
        raise ValueError("invalid_pins")
    light = asked_list[0]

    laid = _laid(_wired(path))
    first_pin_light, (want_x, want_y) = pins[0]
    first_at = laid[first_pin_light]

    ways: list[Way] = []
    for a, b, c, d in _TURNS:
        x, y = _move((a, b, c, d, 0, 0), first_at)
        way: Way = (a, b, c, d, want_x - x, want_y - y)
        if all(_move(way, laid[pl]) == place for pl, place in pins):
            ways.append(way)
    if len(ways) != 1:
        raise ValueError("not_one_way_round")
    rx, ry = _move(ways[0], laid[light])
    return f"{rx},{ry}"
