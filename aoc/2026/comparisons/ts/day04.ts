// Advent of Code 2026, Day 4 — TypeScript comparison implementation.

import { readFileSync } from "node:fs";

const COLOUR: Record<string, number> = {
  r: 0,
  o: 1,
  y: 2,
  g: 3,
  b: 4,
  v: 5,
};

type Readable = readonly [number, number];

function readable(barcode: string): Readable[] {
  const out: Readable[] = [];
  let at = 0;
  for (let i = 0; i < barcode.length; i++) {
    const ch = barcode[i];
    if (ch === "\n") {
      continue;
    }
    if (ch === "?") {
      at++;
      continue;
    }
    const c = COLOUR[ch];
    if (c === undefined) {
      throw new Error("not_a_barcode");
    }
    out.push([at, c]);
    at++;
  }
  return out;
}

function shortest(items: Readable[]): number {
  let count = 1;
  while (true) {
    const asked = new Set<number>();
    const used = new Set<number>();
    for (const [at, colour] of items) {
      const slot = at % count;
      asked.add(slot * 8 + colour);
      used.add(slot);
    }
    if (asked.size === used.size) {
      return count;
    }
    count++;
  }
}

export function partOne(path: string): number {
  const lines = readFileSync(path, "utf8").split("\n").filter((l) => l !== "");
  let sum = 0;
  for (const line of lines) {
    sum += shortest(readable(line));
  }
  return sum;
}

export function partTwo(path: string): number {
  return shortest(readable(readFileSync(path, "utf8")));
}
