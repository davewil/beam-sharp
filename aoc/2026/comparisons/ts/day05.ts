// Advent of Code 2026, Day 5 — TypeScript comparison implementation.

import { readFileSync } from "node:fs";

type Button =
  | { readonly kind: "append"; readonly digits: string }
  | { readonly kind: "times"; readonly by: number }
  | { readonly kind: "over"; readonly by: number }
  | { readonly kind: "swap"; readonly old: string; readonly next: string }
  | { readonly kind: "oct" }
  | { readonly kind: "bksp" };

function octal(n: number): number {
  if (n < 8) {
    return n;
  }
  return octal(Math.trunc(n / 8)) * 10 + (n % 8);
}

function press(shown: number, button: Button): number {
  switch (button.kind) {
    case "append":
      return shown === 0
        ? Number.parseInt(button.digits, 10)
        : Number.parseInt(`${shown}${button.digits}`, 10);
    case "times":
      return shown * button.by;
    case "over":
      return Math.trunc(shown / button.by);
    case "swap":
      return Number.parseInt(String(shown).replaceAll(button.old, button.next), 10);
    case "oct":
      return octal(shown);
    case "bksp":
      return Math.trunc(shown / 10);
  }
}

function parseButton(written: string): Button {
  const name = written.replaceAll("[", "").replaceAll("]", "");
  if (name === "oct") return { kind: "oct" };
  if (name === "bksp") return { kind: "bksp" };
  if (name.startsWith("*")) return { kind: "times", by: Number.parseInt(name.slice(1), 10) };
  if (name.startsWith("/")) return { kind: "over", by: Number.parseInt(name.slice(1), 10) };
  const parts = name.split("->");
  if (parts.length === 2) return { kind: "swap", old: parts[0], next: parts[1] };
  if (parts.length === 1) return { kind: "append", digits: parts[0] };
  throw new Error("not_a_button");
}

function buttons(path: string): Button[] {
  const out: Button[] = [];
  for (const line of readFileSync(path, "utf8").split("\n").filter((l) => l !== "")) {
    for (const w of line.split(" ")) {
      out.push(parseButton(w));
    }
  }
  return out;
}

export function partOne(path: string): number {
  const btns = buttons(path);
  const reached = new Set<number>([0]);
  let frontier: number[] = [0];
  for (let round = 0; round < 3; round++) {
    const nextSet = new Set<number>();
    for (const n of frontier) {
      for (const b of btns) {
        const v = press(n, b);
        nextSet.add(v);
        reached.add(v);
      }
    }
    frontier = Array.from(nextSet);
  }
  let sum = 0;
  for (const n of reached) sum += n;
  return sum;
}

export function partTwo(path: string): number {
  const btns = buttons(path);
  const seen = new Set<number>([0]);
  let fresh: number[] = [0];
  while (fresh.length > 0) {
    const nextFresh: number[] = [];
    for (const n of fresh) {
      for (const b of btns) {
        const p = press(n, b);
        const v = p > 9999 ? n : p;
        if (!seen.has(v)) {
          seen.add(v);
          nextFresh.push(v);
        }
      }
    }
    fresh = nextFresh;
  }
  let sum = 0;
  for (const n of seen) sum += n;
  return sum;
}
