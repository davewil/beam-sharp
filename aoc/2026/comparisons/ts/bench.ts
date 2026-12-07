// In-process benchmark harness for AoC 2026 TypeScript solutions (Days 1-7).

import { argv, hrtime } from "node:process";
import * as day01 from "./day01.ts";
import * as day02 from "./day02.ts";
import * as day03 from "./day03.ts";
import * as day04 from "./day04.ts";
import * as day05 from "./day05.ts";
import * as day06 from "./day06.ts";
import * as day07 from "./day07.ts";

interface Task {
  readonly day: number;
  readonly part: number;
  readonly fn: (path: string) => number | string;
}

const TASKS: readonly Task[] = [
  { day: 1, part: 1, fn: day01.partOne },
  { day: 1, part: 2, fn: day01.partTwo },
  { day: 2, part: 1, fn: day02.partOne },
  { day: 2, part: 2, fn: day02.partTwo },
  { day: 3, part: 1, fn: day03.partOne },
  { day: 3, part: 2, fn: day03.partTwo },
  { day: 4, part: 1, fn: day04.partOne },
  { day: 4, part: 2, fn: day04.partTwo },
  { day: 5, part: 1, fn: day05.partOne },
  { day: 5, part: 2, fn: day05.partTwo },
  { day: 6, part: 1, fn: day06.partOne },
  { day: 6, part: 2, fn: day06.partTwo },
  { day: 7, part: 1, fn: day07.partOne },
  { day: 7, part: 2, fn: day07.partTwo },
];

const [, , inputDir, runsStr] = argv;
if (!inputDir || !runsStr) {
  throw new Error("usage: node bench.ts INPUT_DIR RUNS");
}
const runs = Number.parseInt(runsStr, 10);

const results = TASKS.map((t) => {
  const dayDir = `Day${String(t.day).padStart(2, "0")}`;
  const path = `${inputDir}/${dayDir}/input.txt`;
  const ans = t.fn(path);
  t.fn(path); // second warmup for V8 TurboFan

  const times: number[] = [];
  for (let i = 0; i < runs; i++) {
    const t0 = hrtime.bigint();
    t.fn(path);
    const t1 = hrtime.bigint();
    times.push(Number(t1 - t0) / 1e6);
  }
  times.sort((a, b) => a - b);
  return {
    day: t.day,
    part: t.part,
    answer: String(ans),
    min_ms: Number(times[0].toFixed(4)),
    med_ms: Number(times[Math.floor(runs / 2)].toFixed(4)),
  };
});

console.log(JSON.stringify({ lang: "TypeScript", results }));
