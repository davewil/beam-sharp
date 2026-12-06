// Advent of Code 2026, Day 1 — TypeScript comparison implementation.

import { readFileSync } from "node:fs";

function byCount(path: string): Array<[number, number]> {
  const lines = readFileSync(path, "utf8").split("\n").filter((l) => l !== "");
  const tally = new Map<number, number>();
  for (const line of lines) {
    const id = Number.parseInt(line, 10);
    tally.set(id, (tally.get(id) ?? 0) + 1);
  }
  return Array.from(tally.entries()).sort((a, b) =>
    a[1] !== b[1] ? a[1] - b[1] : a[0] - b[0],
  );
}

function productOfFirstThree(ranked: Array<[number, number]>): number {
  if (ranked.length < 3) {
    throw new Error("fewer_than_three_ids");
  }
  return ranked[0][0] * ranked[1][0] * ranked[2][0];
}

export function partOne(path: string): number {
  return productOfFirstThree(byCount(path).reverse());
}

export function partTwo(path: string): number {
  return productOfFirstThree(byCount(path));
}
