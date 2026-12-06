// Advent of Code 2026, Day 2 — TypeScript comparison implementation.

import { readFileSync } from "node:fs";

const COLOUR: Record<string, number> = {
  r: 0,
  o: 1,
  y: 2,
  g: 3,
  b: 4,
  v: 5,
};

function colours(program: string): number[] {
  const out: number[] = new Array(program.length);
  for (let i = 0; i < program.length; i++) {
    const c = COLOUR[program[i]];
    if (c === undefined) {
      throw new Error("not_a_colour");
    }
    out[i] = c;
  }
  return out;
}

function walk(cs: number[]): number {
  let at = 0;
  let total = 0;
  for (const to of cs) {
    total += ((to - at + 5) % 6) + 1;
    at = to;
  }
  return total;
}

function bestOrder(cs: number[]): number[] {
  return [...cs].sort((a, b) => ((6 - a) % 6) - ((6 - b) % 6));
}

function lines(path: string): string[] {
  return readFileSync(path, "utf8").split("\n").filter((l) => l !== "");
}

export function partOne(path: string): number {
  let sum = 0;
  for (const line of lines(path)) {
    sum += walk(colours(line));
  }
  return sum;
}

export function partTwo(path: string): number {
  let sum = 0;
  for (const line of lines(path)) {
    sum += walk(bestOrder(colours(line)));
  }
  return sum;
}
