// Advent of Code 2026, Day 3 — TypeScript comparison implementation.

import { readFileSync } from "node:fs";

type Point = readonly [number, number];

// Pack (r, c) into a single JS safe integer key for Set lookups (avoids string allocs).
const KEY_SHIFT = 1 << 16;
const KEY_BIAS = 1 << 15;
function key(r: number, c: number): number {
  return (r + KEY_BIAS) * KEY_SHIFT + (c + KEY_BIAS);
}

function groups(path: string): string[][] {
  return readFileSync(path, "utf8")
    .split("\n\n")
    .map((block) => block.split("\n").filter((l) => l !== ""))
    .filter((rows) => rows.length > 0);
}

function cols(row: string): number[] {
  const out: number[] = [];
  for (let c = 0; c < row.length; c++) {
    const ch = row[c];
    if (ch === "#") {
      out.push(c);
    } else if (ch !== ".") {
      throw new Error("not_a_map_row");
    }
  }
  return out;
}

function spots(rows: string[]): Point[] {
  const out: Point[] = [];
  for (let r = 0; r < rows.length; r++) {
    for (const c of cols(rows[r])) {
      out.push([r, c]);
    }
  }
  return out;
}

function squares(rows: string[]): number {
  const trees = new Set<number>();
  const rowCols: number[][] = rows.map(cols);
  for (let r = 0; r < rowCols.length; r++) {
    for (const c of rowCols[r]) {
      trees.add(key(r, c));
    }
  }
  let count = 0;
  for (let r = 0; r < rowCols.length; r++) {
    const cs = rowCols[r];
    for (let i = 0; i < cs.length; i++) {
      const a = cs[i];
      for (let j = i + 1; j < cs.length; j++) {
        const b = cs[j];
        const nr = r + b - a;
        if (trees.has(key(nr, a)) && trees.has(key(nr, b))) {
          count++;
        }
      }
    }
  }
  return count;
}

function squaresTurned(rows: string[]): number {
  const pts = spots(rows);
  const trees = new Set<number>();
  for (const [r, c] of pts) {
    trees.add(key(r, c));
  }
  let count = 0;
  for (const [r, c] of pts) {
    for (const [r2, c2] of pts) {
      if (c2 > c && r2 >= r) {
        const down = r2 - r;
        const across = c2 - c;
        if (
          trees.has(key(r + across, c - down)) &&
          trees.has(key(r + down + across, c + across - down))
        ) {
          count++;
        }
      }
    }
  }
  return count;
}

export function partOne(path: string): number {
  let sum = 0;
  for (const rows of groups(path)) {
    sum += squares(rows);
  }
  return sum;
}

export function partTwo(path: string): number {
  let sum = 0;
  for (const rows of groups(path)) {
    sum += squaresTurned(rows);
  }
  return sum;
}
