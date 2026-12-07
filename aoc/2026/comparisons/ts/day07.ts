// Advent of Code 2026, Day 7 — TypeScript comparison implementation.
//
// The same method as the B# solution: every line is an equation over the
// places it names, and all of them are solved together by Gauss-Jordan
// elimination in whole numbers. A row is kept for the smallest name left in
// it, which is the name B# keeps it for while a row holds 32 names or fewer
// (BEAM key order); on the real input no row holds more than 9. The largest
// intermediate value there needs 22 bits, well inside a double's 53.

import { readFileSync } from "node:fs";

interface Row {
  readonly coeffs: Map<string, number>;
  readonly x: number;
  readonly y: number;
}

function lines(path: string): string[] {
  return readFileSync(path, "utf8").split("\n").filter((l) => l !== "");
}

function numbers(text: string): [number, number] {
  const parts = text.split(",");
  if (parts.length !== 2) throw new Error("not_two_numbers");
  return [Number.parseInt(parts[0], 10), Number.parseInt(parts[1], 10)];
}

function equation(terms: ReadonlyArray<readonly [string, number]>, x: number, y: number): Row {
  const c = new Map<string, number>();
  for (const [n, k] of terms) c.set(n, (c.get(n) ?? 0) + k);
  for (const [n, k] of c) if (k === 0) c.delete(n);
  return { coeffs: c, x, y };
}

function read(words: readonly string[]): Row {
  if (words.length === 4 && words[1] === "is" && words[2] === "at") {
    const [x, y] = numbers(words[3]);
    return equation([[words[0], 1]], x, y);
  }
  if (words.length === 6 && words[1] === "is" && words[2] === "between" && words[4] === "and") {
    return equation([[words[0], 2], [words[3], -1], [words[5], -1]], 0, 0);
  }
  if (words.length === 5 && words[1] === "is" && words[3] === "from") {
    const [x, y] = numbers(words[2]);
    return equation([[words[0], 1], [words[4], -1]], x, y);
  }
  throw new Error("not_an_instruction");
}

function gcd(a: number, b: number): number {
  while (b !== 0) [a, b] = [b, a % b];
  return Math.abs(a);
}

// `row` with `n` taken out of it by `by`, in whole numbers: a·row − b·by.
function cancel(row: Row, by: Row, n: string): Row {
  const a = by.coeffs.get(n)!;
  const b = row.coeffs.get(n)!;
  const c = new Map<string, number>();
  for (const [k, v] of row.coeffs) c.set(k, a * v);
  for (const [k, v] of by.coeffs) c.set(k, (c.get(k) ?? 0) - b * v);
  let x = a * row.x - b * by.x;
  let y = a * row.y - b * by.y;
  let g = gcd(x, y);
  for (const [k, v] of c) {
    if (v === 0) c.delete(k);
    else g = gcd(g, v);
  }
  if (g > 1) {
    for (const [k, v] of c) c.set(k, v / g);
    x /= g;
    y /= g;
  }
  return { coeffs: c, x, y };
}

function smallest(names: Iterable<string>, wanted: (n: string) => boolean): string | undefined {
  let first: string | undefined;
  for (const n of names) if (wanted(n) && (first === undefined || n < first)) first = n;
  return first;
}

function solved(rows: readonly Row[]): Map<string, Row> {
  const kept = new Map<string, Row>();
  for (let row of rows) {
    for (;;) {
      const n = smallest(row.coeffs.keys(), (k) => kept.has(k));
      if (n === undefined) break;
      row = cancel(row, kept.get(n)!, n);
    }
    const n = smallest(row.coeffs.keys(), () => true);
    if (n === undefined) {
      if (row.x !== 0 || row.y !== 0) throw new Error(`contradiction ${row.x},${row.y}`);
      continue;
    }
    for (const [k, r] of kept) if (r.coeffs.has(n)) kept.set(k, cancel(r, row, n));
    kept.set(n, row);
  }
  return kept;
}

function whole(k: number, c: number): number {
  if (k % c !== 0) throw new Error(`not_whole ${k}/${c}`);
  return k / c;
}

function find(input: readonly string[], name: string): string {
  const kept = solved(input.map((l) => read(l.split(" "))));
  const row = kept.get(name);
  if (row === undefined || row.coeffs.size !== 1) throw new Error(`cannot_place ${name}`);
  const c = row.coeffs.get(name)!;
  return `${whole(row.x, c)},${whole(row.y, c)}`;
}

export function partOne(path: string): string {
  return find(lines(path), "SHOVEL");
}

export function partTwo(path: string): string {
  return find(lines(path), "X");
}
