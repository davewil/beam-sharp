// Advent of Code 2026, Day 6 — TypeScript comparison implementation.

import { readFileSync } from "node:fs";

type Coord = readonly [number, number];
type Way = readonly [number, number, number, number, number, number];

const TURNS: ReadonlyArray<readonly [number, number, number, number]> = [
  [1, 0, 0, 1],
  [1, 0, 0, -1],
  [-1, 0, 0, 1],
  [-1, 0, 0, -1],
  [0, 1, 1, 0],
  [0, 1, -1, 0],
  [0, -1, 1, 0],
  [0, -1, -1, 0],
];

function lines(path: string): string[] {
  return readFileSync(path, "utf8").split("\n").filter((l) => l !== "");
}

function wired(path: string): Map<number, number[]> {
  const adjSets = new Map<number, Set<number>>();
  const add = (u: number, v: number): void => {
    let s = adjSets.get(u);
    if (!s) {
      s = new Set<number>();
      adjSets.set(u, s);
    }
    s.add(v);
  };
  for (const line of lines(path)) {
    const sides = line.split("-");
    if (sides.length !== 2) throw new Error("not_a_manual_line");
    const a = Number.parseInt(sides[0], 10);
    for (const other of sides[1].split(",")) {
      const b = Number.parseInt(other, 10);
      add(a, b);
      add(b, a);
    }
  }
  const out = new Map<number, number[]>();
  for (const [k, s] of adjSets) {
    out.set(k, Array.from(s));
  }
  return out;
}

export function partOne(path: string): number {
  const graph = wired(path);
  let lights = Array.from(graph.keys());
  while (lights.length > 1) {
    const left = new Set<number>(lights);
    lights = lights.filter((light) => {
      const beside = graph.get(light)!;
      return beside.length === 4 && beside.every((n) => left.has(n));
    });
  }
  if (lights.length !== 1) throw new Error("no_middle");
  return lights[0];
}

function far(graph: Map<number, number[]>, start: number): Map<number, number> {
  const dist = new Map<number, number>([[start, 0]]);
  let edge: number[] = [start];
  let wires = 1;
  while (edge.length > 0) {
    const nextEdge: number[] = [];
    for (const light of edge) {
      for (const other of graph.get(light)!) {
        if (!dist.has(other)) {
          dist.set(other, wires);
          nextEdge.push(other);
        }
      }
    }
    edge = nextEdge;
    wires++;
  }
  return dist;
}

function laid(graph: Map<number, number[]>): Map<number, Coord> {
  const corners: number[] = [];
  for (const [light, beside] of graph) {
    if (beside.length === 2) corners.push(light);
  }
  if (corners.length < 2) throw new Error("no_corners");
  const [first, ...others] = corners;
  const d1 = far(graph, first);
  others.sort((a, b) => d1.get(a)! - d1.get(b)!);
  const nearest = others[0];
  const d2 = far(graph, nearest);
  const side = d1.get(nearest)!;

  const out = new Map<number, Coord>();
  for (const [light, s] of d1) {
    const o = d2.get(light)!;
    out.set(light, [(s + o - side) / 2, (s - o + side) / 2]);
  }
  return out;
}

function move(way: Way, at: Coord): Coord {
  const [a, b, c, d, right, down] = way;
  const [row, col] = at;
  return [a * row + b * col + right, c * row + d * col + down];
}

export function partTwo(path: string): string {
  const pinnedPath = path.replace("input.txt", "pins.txt");
  const pins: Array<readonly [number, Coord]> = [];
  const asked: number[] = [];
  for (const line of lines(pinnedPath)) {
    const parts = line.split("-");
    if (parts.length === 2) {
      const xy = parts[1].split(",");
      pins.push([
        Number.parseInt(parts[0], 10),
        [Number.parseInt(xy[0], 10), Number.parseInt(xy[1], 10)],
      ]);
    } else if (parts.length === 1) {
      asked.push(Number.parseInt(parts[0], 10));
    }
  }
  if (asked.length !== 1 || pins.length === 0) throw new Error("invalid_pins");

  const coords = laid(wired(path));
  const [firstPin, [wantX, wantY]] = pins[0];
  const firstAt = coords.get(firstPin)!;

  const ways: Way[] = [];
  for (const [a, b, c, d] of TURNS) {
    const [x, y] = move([a, b, c, d, 0, 0], firstAt);
    const way: Way = [a, b, c, d, wantX - x, wantY - y];
    if (
      pins.every(([pl, [px, py]]) => {
        const [mx, my] = move(way, coords.get(pl)!);
        return mx === px && my === py;
      })
    ) {
      ways.push(way);
    }
  }
  if (ways.length !== 1) throw new Error("not_one_way_round");
  const [rx, ry] = move(ways[0], coords.get(asked[0])!);
  return `${rx},${ry}`;
}
