# Advent of Code 2026 — Five-Language Comparison & Benchmarks (Days 1–7)

**B#, Elixir, Go, TypeScript, and Python** solving Advent of Code 2026 Days 1–7 (Parts 1 & 2) using
the **same algorithms** across all five languages, cross-verified for identical outputs and
benchmarked in-process.

## What is compared (and fairness rules)

- **Same algorithm across all five languages.** Each implementation follows the algorithm of
  the B# solutions in [`../Day01/`](../Day01/day01.bs)–[`../Day07/`](../Day07/day07.bs) — for
  example, Day 3 enumerates row/all pairs against a set, Day 4 checks `size(asked) == size(used)`
  without early-exit shortcuts, Day 5 runs breadth-first search with the 4-digit cap, and Day 6
  peels rings and solves Part 2 via two corner BFS passes plus all eight dihedral transforms, and
  Day 7 solves every line together by Gauss-Jordan elimination in whole numbers, keeping each row
  for the smallest name left in it (the name B# keeps it for, by BEAM key order).
  Within that algorithm each port is written idiomatically, so a port may hoist or fuse a step the
  B# version repeats; where that moves a number, the analysis below says so (Day 1, Day 3).
- **No startup or compile time inside the timings.** B# (`bsc`), Elixir (`elixirc`), and Go
  (`go build`) are compiled ahead of time; TypeScript is strictly type-checked (`tsc --noEmit`) and
  loaded once on Node (v26 on the laptop, v24 on the M4) before timing begins; Python imports happen before timing begins.
- **Each timing is one whole part.** Every language times the same call, `part(path)`: reading the
  input file, parsing it and solving, after two untimed warm-up calls. Reading and parsing are
  inside every number, in every language.
- **Every answer is checked first.** [`run.sh`](run.sh) fails if any of the five languages disagrees
  on any of the 14 answers.
- **Clean BEAM heaps.** Following [`../../bench/fib/fibbench.erl`](../../bench/fib/fibbench.erl),
  every timed B# and Elixir iteration runs in a fresh BEAM process so garbage from one run never
  spills into the next (an Erlang process inside one VM, not a new VM). Go, Python and
  TypeScript have no equivalent: their iterations share one heap.
- **Reproducible synthetic inputs (real inputs supported too).** Because real AoC 2026 inputs are
  not committed to this repository, [`gen_inputs.py`](gen_inputs.py) generates seeded inputs
  matching the exact formats and scales of Days 1–7. Pass `--real` to [`run.sh`](run.sh) to
  benchmark against local `DayNN/input.txt` (and `Day06/pins.txt`) files instead.

### Synthetic workload scales (`gen_inputs.py`)

| Day | Input shape | Answers (all 5 agree) |
|---|---|---|
| Day 1 | 5,000 integer IDs across 250 distinct values | P1: `4543006`, P2: `2052000` |
| Day 2 | 1 program line of 2,000 rainbow colour letters (`r,o,y,g,b,v`) | P1: `6973`, P2: `11995` |
| Day 3 | 50×50 grid (~15% trees, ~375 `#`) | P1: `32`, P2: `278` |
| Day 4 | 100 barcodes × 200 chars = 20,000 positions (~12% readable, global period 180) | P1: `6501`, P2: `180` |
| Day 5 | 8 buttons covering all 6 button kinds (`append`, `*`, `/`, `swap`, `oct`, `bksp`) | P1: `6861`, P2: `42337525` |
| Day 6 | 61×61 light grid (3,721 lights, shuffled IDs) + 3 asymmetric pins | P1: `1274`, P2: `38,48` |
| Day 7 | 792 place instructions (392 midpoint lines, 124 anchor lines; 30 lines are repeats) with knots, backward lines and decoys | P1: `12918,7123`, P2: `16143,9748` |

---

## Code size & ergonomics (Days 1–6)

Non-blank, non-comment source lines (excluding docstrings and harness files):

| Day | B# | Python | Elixir | TypeScript | Go |
|---|---:|---:|---:|---:|---:|
| Day 01 | 15 | 15 | 22 | 24 | 53 |
| Day 02 | 26 | 23 | 28 | 49 | 71 |
| Day 03 | 46 | 46 | 58 | 95 | 108 |
| Day 04 | 29 | 28 | 34 | 58 | 77 |
| Day 05 | 49 | 70 | 61 | 93 | 159 |
| Day 06 | 100 | 98 | 97 | 135 | 221 |
| **Total** | **265** | **280** | **300** | **454** | **689** |

*(B# also shares 17 code lines in [`../Input/input.bs`](../Input/input.bs) across all six days,
bringing its combined total to 282 lines — two more than Python and still shorter than Elixir,
while statically typed and exhaustiveness-checked. It was 272, under both, until Day 3 grew by ten
lines on 2026-12-06: two so that each row is read once, and eight for part two's counting fold.)*

### Language & idiom highlights (Days 1–6)

- **Day 1 (frequency tally & ranking):** B# and Elixir read as straight top-to-bottom pipelines
  (`|>`). Python is equally short via `collections.Counter`. Go needs a helper struct (`idCount`),
  manual map-to-slice materialisation, and `slices.SortFunc`.
- **Day 2 (colour stream & wrap distance):** B# and Elixir parse bytes directly via binary clause
  heads (`(<<"r", rest>>) -> ...`) with an explicit catch-all error clause. Go and TypeScript loop
  over byte/character indices.
- **Day 3 (grid squares & rotated squares):** B#'s list comprehensions and `List.Fold`s with
  `Enum.WithIndex` and tuple-keyed `set<(int, int)>` take 46 lines. Python needs 46 lines with
  tuple sets. Go uses a value-type `point` struct key (`map[point]struct{}`). TypeScript has no
  value-equality tuple keys in `Set`, so it packs `(r, c)` into a safe integer key to avoid
  per-lookup string allocations.
- **Day 4 (barcode period search across 20,000 positions):** B# (29 lines) matches Python (28 lines)
  by skipping newlines directly in the binary clause block (`(<<"\n", rest>>) -> Marks(rest)`),
  using `Enum.WithIndex`, checking `Settle(asked, == asked, _, count)` via a pin-style equality
  clause head, and counting unique pairs directly with `Set.Size(Set.FromList(...))` (F84).
- **Day 5 (calculator buttons & 4-digit BFS):** The sharpest contrast in sum-type ergonomics. B#
  declares `type Button = (:append, string) | (:times, int) | (:over, int) | (:swap, string, string)
  | :oct | :bksp` in one line, dispatches exhaustively in a 7-clause block, and updates the BFS
  frontier with `var` bindings plus `Set.ToList` / `Set.Union` (49 lines total).
  Elixir uses untyped tagged tuples (61 lines). Python uses `match`/`case` over union tuples (70
  lines). TypeScript uses a discriminated union (93 lines). Go emulates a sum type with a
  `buttonKind` enum + fat struct (159 lines, 3.2× B#).
- **Day 6 (ring peeling, 2-corner BFS & 8 dihedral transforms):** B# (100 lines) stays on par with
  Elixir (97) and Python (98) while statically typing the graph (`map<int, list<int>>`), the
  coordinate layout (`map<int, (int, int)>`), and `type Way = (int, int, int, int, int, int)`.
  Pattern matching `[a, b, c, d]` for 4-neighbour interior lights, `for (light, [_, _]) in
  Map.ToList(wired)` for corners, `Set.ToList` for deduplication, and `var` local bindings in
  `Where`, `Placed`, `Shifted`, `From`, `Along`, and `Spread` keep the graph passes linear and
  readable. Go takes 221 lines for the same logic.

---

## Benchmarks on x86_64, synthetic inputs (all 5 languages, Days 1–6)

Measured on **2026-12-06** — Linux 7.2.15 (`x86_64`), Intel Core i7-8550U (8 threads), **15 timed
runs** (+ 2 warmup runs) per part:

- **B#**: `bsc` (HEAD) on Erlang/OTP 29 (`erts-17.1`, JIT)
- **Elixir**: 1.20.4 compiled on Erlang/OTP 29 (`erts-17.1`, JIT)
- **Go**: 1.27.3 (`linux/amd64`)
- **TypeScript**: 6.0.3 (`tsc --noEmit` strict) executed on Node v26.12.0 (V8)
- **Python**: 3.14.8 (CPython)

### Median execution time (ms)

| Task | B# | Elixir | Go | TypeScript | Python | B# / Elixir | B# / Fastest |
|---|---:|---:|---:|---:|---:|---:|---:|
| Day 01 P1 | 3.99 | 2.01 | **0.35** | 1.36 | 1.12 | 1.98× | 11.53× |
| Day 01 P2 | 4.08 | 1.94 | **0.30** | 0.89 | 1.03 | 2.10× | 13.79× |
| Day 02 P1 | 0.27 | 0.18 | **0.05** | 0.23 | 0.31 | 1.52× | 5.91× |
| Day 02 P2 | 0.74 | 0.87 | **0.12** | 0.47 | 0.55 | **0.84×** | 5.91× |
| Day 03 P1 | 2.32 | 0.64 | **0.17** | 0.28 | 0.67 | 3.61× | 14.06× |
| Day 03 P2 | 6.43 | 5.12 | **1.69** | 3.22 | 8.55 | 1.26× | 3.80× |
| Day 04 P1 | 28.26 | 30.36 | 17.40 | **16.01** | 30.11 | **0.93×** | 1.76× |
| Day 04 P2 | 141.79 | 134.46 | 32.42 | **22.90** | 62.07 | 1.05× | 6.19× |
| Day 05 P1 | 0.32 | 0.16 | **0.06** | 0.12 | 0.19 | 2.04× | 5.33× |
| Day 05 P2 | 41.81 | 34.18 | **5.37** | 7.77 | 29.55 | 1.22× | 7.79× |
| Day 06 P1 | 27.62 | 27.66 | **9.44** | 11.40 | 33.60 | **1.00×** | 2.93× |
| Day 06 P2 | 27.02 | 23.99 | **4.34** | 8.67 | 12.40 | 1.13× | 6.23× |
| **TOTAL** | **284.67** | **261.57** | **71.70** | **73.32** | **180.14** | **1.09×** | **3.97×** |

### Minimum execution time (ms)

| Task | B# | Elixir | Go | TypeScript | Python | B# / Elixir | B# / Fastest |
|---|---:|---:|---:|---:|---:|---:|---:|
| Day 01 P1 | 3.59 | 1.94 | **0.27** | 0.72 | 0.92 | 1.85× | 13.33× |
| Day 01 P2 | 3.85 | 1.82 | **0.23** | 0.70 | 0.94 | 2.11× | 16.61× |
| Day 02 P1 | 0.22 | 0.17 | **0.04** | 0.11 | 0.27 | 1.35× | 5.76× |
| Day 02 P2 | 0.66 | 0.79 | **0.12** | 0.44 | 0.52 | **0.84×** | 5.65× |
| Day 03 P1 | 2.02 | 0.60 | **0.14** | 0.21 | 0.53 | 3.36× | 14.85× |
| Day 03 P2 | 5.93 | 4.72 | **1.45** | 2.37 | 7.44 | 1.26× | 4.08× |
| Day 04 P1 | 26.34 | 28.52 | 14.74 | **13.75** | 28.51 | **0.92×** | 1.91× |
| Day 04 P2 | 129.24 | 124.54 | 24.92 | **21.34** | 58.04 | 1.04× | 6.06× |
| Day 05 P1 | 0.27 | 0.14 | **0.05** | 0.08 | 0.13 | 1.92× | 5.14× |
| Day 05 P2 | 38.20 | 31.56 | **4.60** | 5.83 | 27.73 | 1.21× | 8.31× |
| Day 06 P1 | 26.26 | 26.37 | **7.89** | 9.81 | 30.77 | **1.00×** | 3.33× |
| Day 06 P2 | 24.91 | 23.34 | **3.82** | 5.62 | 10.50 | 1.07× | 6.53× |
| **TOTAL** | **261.51** | **244.51** | **58.26** | **60.99** | **166.30** | **1.07×** | **4.49×** |

---

## What the numbers actually show

### 1. B# vs Elixir on the same BEAM VM: **1.07× total min / 1.09× total median (BEAM parity)**

Across all 12 workloads combined, B# tracks idiomatic Elixir within 7–9% on the exact same OTP 29
runtime, and beats or ties Elixir on **Day 2 P2**, **Day 4 P1**, and **Day 6 P1**:

- **Day 2 P2 (B# beats Elixir: 0.84×):** B#'s `Enum.SortBy` lowers to a Schwartzian transform over
  `lists:keysort/2` ([`bs_emit.erl`](../../../compiler/src/bs_emit.erl), the `Enum.SortBy` row), calling the
  key lambda $O(N)$ times. Before that optimisation (when `Enum.SortBy` used `lists:sort/2` calling
  the key $O(N \log N)$ times), B# was 1.63× slower than Elixir here (`1.22 ms` → `0.66 ms` min, a
  1.85× speedup).
- **Day 4 P1 (B# beats Elixir: 0.92×):** B#'s `Set.FromList` lowers directly to
  `maps:from_keys(Xs, [])` and `Set.Size` to `erlang:map_size/1`, avoiding the `%MapSet{}` wrapper
  struct overhead Elixir pays inside `MapSet.new/2`. `Enum.WithIndex` also emits a single-pass
  recursive loop rather than `lists:zip` over `lists:seq`.
- **Day 3 P1 (B# was 3.36× Elixir in these runs):** [`day03.bs`](../Day03/day03.bs) wrote
  `for int a in Cols(row) for int b in Cols(row) when b > a`, which re-parsed `Cols(row)` on every
  outer `a`, and it materialises the full edge list before `List.Filter`. Elixir precomputes
  `row_cols` once and counts via `Enum.reduce`. The re-parse was taken out on 2026-12-06, after these
  runs; the edge list is still built. See the Apple Silicon section.
- **Day 1 (B# is ~1.9–2.1× Elixir):** [`Input.Ints`](../Input/input.bs) validates UTF-8 via
  `ValidateAs<string>`, splits keeping empty pieces then filters them, and folds with a `Map.Update`
  closure per line; Elixir uses `String.split("\n", trim: true)` and `Enum.frequencies/1`.
- **Days 5 & 6 (1.00×–1.22× Elixir):** On graph peeling, BFS, and button-press search — the
  heaviest Days 5–6 workloads — B# matches Elixir (`1.00×` on Day 6 P1, `1.07×` min on Day 6 P2).

### 2. BEAM vs native / JIT / interpreted runtimes

- **Go (`58.26 ms` total min)** is fastest overall — ~4.5× faster than B#/Elixir — thanks to
  ahead-of-time native codegen, unboxed structs/slices, and in-place mutation.
- **TypeScript on Node v26 / V8 (`60.99 ms` min)** tracks within 1.05× of Go, and edges Go on Day 4
  (`13.75 ms` / `21.34 ms` vs `14.74 ms` / `24.92 ms`). Because JS/TS lacks value-equality tuples
  in `Set`, packing `(slot, colour)` into a single integer key (`slot * 8 + colour`) makes V8's
  `Set<number>` faster than Go's 2-word `map[slotColour]struct{}`.
- **Python 3.14 (`166.30 ms` min)** sits between V8 and BEAM overall (~1.5× faster than B#/Elixir
  in total, mostly on Day 4 P2 where CPython's mutable `set` avoids persistent map copies). B# beats
  Python on **Day 2 P1**, **Day 3 P2**, **Day 4 P1**, and **Day 6 P1**.

---

## Benchmarks on Apple Silicon, real inputs (Days 1–7)

The tables above use the synthetic inputs on an x86_64 laptop. This section is the same
[`run.sh`](run.sh) run with `--runs 15` against the real puzzle inputs, which are gitignored and not
in this repository. They were passed with `--inputs`, because the clean checkout the run was made
from has no inputs; `--real` does the same from a checkout that holds them. All five languages gave
the same answer to all fourteen parts; `run.sh` compares them once every harness has run, and fails
the run if any differ. Every day was measured again in this one run, not only Day 7.

![B# time divided by Elixir time for each of the fourteen parts, real inputs on an Apple M4](bsharp-vs-elixir-m4.svg)

**Method.** The same as above: each number is one whole `part(path)` call, so reading, parsing and
solving are all included, after two untimed warm-up calls. B# and Elixir each run in their own warm VM, both
OTP 28.5, and give every timed call a fresh Erlang process. Go, TypeScript and Python time the call with their own
clocks inside one already-running process. No process start or compile time is included in any
language. Each table gives the median and the minimum of 15 timed calls.

**Machine.** Measured 2026-12-07 on an Apple M4 (10 cores, 16 GB) running macOS 27.0 (build 26A428), arm64:

- **B#**: `bsc` built in a clean checkout of `master` at the commit before this README change, on
  Erlang/OTP 28.5 (erts 16.4, JIT), the version `.tool-versions` pins.
- **Elixir**: 1.20.1, built for OTP 28, running on the same OTP 28.5 release as B#. Homebrew's
  Elixir 1.20.4 is built for OTP 29, so it was left off `PATH` to keep both BEAM languages on one
  OTP release.
- **Go**: 1.24.5 (`darwin/arm64`).
- **TypeScript**: type-checked strictly by `tsc` 6.0.3, then run on Node v24.19.0, which strips
  the types itself.
- **Python**: CPython 3.14.7.

### Median time per part (ms)

| Part | B# | Elixir | Go | TypeScript | Python | B# / Elixir | B# / fastest |
|---|---:|---:|---:|---:|---:|---:|---:|
| Day 01 P1 | 0.76 | 0.40 | **0.10** | 0.26 | 0.21 | 1.90× | 7.65× |
| Day 01 P2 | 0.76 | 0.43 | **0.10** | 0.18 | 0.21 | 1.78× | 7.29× |
| Day 02 P1 | 0.04 | 0.03 | **0.01** | 0.02 | 0.06 | 1.29× | 2.97× |
| Day 02 P2 | 0.12 | 0.12 | **0.02** | 0.08 | 0.10 | 1.05× | 6.04× |
| Day 03 P1 | 1.06 | 0.86 | **0.17** | 0.33 | 1.02 | 1.24× | 6.19× |
| Day 03 P2 | 21.57 | 21.07 | **7.03** | 22.64 | 38.92 | 1.02× | 3.07× |
| Day 04 P1 | 1.88 | 1.90 | **0.62** | 0.80 | 3.68 | 0.99× | 3.05× |
| Day 04 P2 | 2314.59 | 2245.62 | **372.77** | 536.52 | 1055.59 | 1.03× | 6.21× |
| Day 05 P1 | 0.19 | 0.12 | **0.02** | 0.03 | 0.04 | 1.55× | 9.52× |
| Day 05 P2 | 17.19 | 14.66 | **2.16** | 3.45 | 11.73 | 1.17× | 7.97× |
| Day 06 P1 | 5.04 | 4.55 | **1.03** | 1.78 | 4.67 | 1.11× | 4.88× |
| Day 06 P2 | 5.09 | 4.23 | **0.77** | 0.92 | 2.09 | 1.21× | 6.63× |
| Day 07 P1 | 31.04 | 32.86 | **5.36** | 7.97 | 11.23 | 0.94× | 5.79× |
| Day 07 P2 | 32.27 | 35.86 | **5.39** | 7.90 | 11.13 | 0.90× | 5.98× |
| **Total** | **2431.59** | **2362.71** | **395.56** | **582.89** | **1140.67** | **1.03×** | **6.15×** |

### Minimum time per part (ms)

| Part | B# | Elixir | Go | TypeScript | Python | B# / Elixir | B# / fastest |
|---|---:|---:|---:|---:|---:|---:|---:|
| Day 01 P1 | 0.73 | 0.38 | **0.09** | 0.19 | 0.21 | 1.91× | 7.73× |
| Day 01 P2 | 0.72 | 0.41 | **0.10** | 0.18 | 0.21 | 1.76× | 7.61× |
| Day 02 P1 | 0.03 | 0.03 | **0.01** | 0.02 | 0.06 | 1.11× | 2.62× |
| Day 02 P2 | 0.11 | 0.11 | **0.02** | 0.08 | 0.10 | 1.02× | 6.04× |
| Day 03 P1 | 1.00 | 0.83 | **0.16** | 0.26 | 1.01 | 1.21× | 6.09× |
| Day 03 P2 | 21.10 | 18.67 | **6.37** | 22.13 | 36.58 | 1.13× | 3.31× |
| Day 04 P1 | 1.80 | 1.50 | **0.61** | 0.73 | 3.49 | 1.20× | 2.96× |
| Day 04 P2 | 2215.55 | 2124.14 | **361.68** | 531.68 | 1012.01 | 1.04× | 6.13× |
| Day 05 P1 | 0.11 | 0.09 | **0.02** | 0.03 | 0.04 | 1.25× | 5.80× |
| Day 05 P2 | 16.92 | 14.30 | **2.13** | 3.34 | 11.34 | 1.18× | 7.96× |
| Day 06 P1 | 4.88 | 4.36 | **1.01** | 1.59 | 4.45 | 1.12× | 4.82× |
| Day 06 P2 | 5.03 | 4.10 | **0.74** | 0.87 | 2.03 | 1.22× | 6.80× |
| Day 07 P1 | 30.12 | 31.95 | **5.31** | 7.66 | 10.56 | 0.94× | 5.68× |
| Day 07 P2 | 30.60 | 31.72 | **5.29** | 7.32 | 10.73 | 0.96× | 5.79× |
| **Total** | **2328.70** | **2232.59** | **383.53** | **576.06** | **1092.80** | **1.04×** | **6.07×** |

### What the Apple Silicon numbers show

- **One part still takes almost all the time.** Day 4 part two runs for 2.2 to 2.3 seconds in B#
  and Elixir, out of about 2.4 seconds in all, and B# and Elixir are close on it (1.03× median, 1.04×
  minimum). The totals put B# at 1.03× Elixir by median and 1.04× by minimum.
- **Without that part, B# and Elixir are level**: the other thirteen parts take 117.0 ms in B#
  against 117.1 ms in Elixir by median, and 113.1 against 108.5 ms (1.04×) by minimum. Before Day
  3 was rewritten, the eleven parts other than Day 4 part two were about 2× Elixir, and Day 3 made
  most of that.
- **Day 3 is 1.24× and 1.02× Elixir now (median), down from 11.6× and 2.7× in the earlier M4 run.**
  The earlier B#
  [`day03.bs`](../Day03/day03.bs) read each row again for every tree in it, and built every
  candidate pair before filtering them, because a `when` may not call a function; the Elixir port
  did neither. On 2026-12-06 the B# source was changed to work out each row's columns once and to
  count part two in a `List.Fold`; part one still builds its list of edges and filters it. Most of
  the gap went with those changes, which places it in how the source was written rather than in
  what `bsc` emits.
- **Day 7 is a little faster in B# than in Elixir: 0.94× and 0.90× by median, 0.94× and 0.96× by
  minimum**: by median, about 31 to 32 ms a part in B# and 33 to 36 ms in Elixir. That makes it the second-largest
  part after Day 4 part two in B# and Elixir (in Go, TypeScript and Python, Day 3 part two takes
  longer). All five ports do the same arithmetic: on the real input no intermediate value needs
  more than 22 bits and no row holds more than 9 names, so Go's `int` and TypeScript's `number`
  are exact, and "smallest name first" is the same pivot order as B#'s BEAM key order (which sorts
  maps of 32 keys or fewer). One difference is idiom: when a row is kept, B# and Elixir build a new
  map of every kept row, while Go, TypeScript and Python update the few rows that hold the new
  name in place. How much of the gap to them that accounts for was not measured.
- **Days 1 and 2 are under a millisecond in every language.** Day 1's 1.8× to 1.9× was not
  profiled. The B# version reads through [`Input.Ints`](../Input/input.bs), which validates the
  text and filters empty lines, and tallies with a `Map.Update` fold
  ([`ByCount`](../Day01/day01.bs)); the Elixir port uses `String.split(trim: true)` and
  `Enum.frequencies`. The gap was similar on the laptop (1.85× to 2.11×).
- **Days 4 to 6 are 0.99× to 1.21× Elixir by median**, except Day 5 part one, a part of about
  0.1 ms that came out at 1.55× by median and 1.25× by minimum. On the laptop's synthetic input
  they ranged from 0.93× by median (Day 4 part one) to about 2× (Day 5 part one).
- **Go is fastest on every part**, about 6.1× B# in total by median. TypeScript is about 4.2× and
  Python about 2.1× faster than B# in total. Almost all of that comes from Day 4 part two. Why the
  BEAM is slower there was not profiled on the M4; the TypeScript port packs each pair into one
  integer key, so it allocates no tuples, and the laptop section puts Python's lead there down to
  CPython's mutable `set`. On Day 7, by median, Go is about 5.8× to 6.0× B#, TypeScript about 3.9×
  to 4.1×, and Python about 2.8× to 2.9×.
- **These are one run's numbers.** A run on the same machine fifteen minutes earlier, before the
  review changes to the Python, Go and TypeScript Day 7 ports, had Day 4 part two faster by median,
  by 7% in B# and 4% in Elixir, and small parts moved more: Day 5 part one's median was 1.21× there. The
  machine was not otherwise idle; another session was working on it.

### Which B# helpers are `private`

Every helper in [`Day01`](../Day01/day01.bs)–[`Day07`](../Day07/day07.bs) is `private`. The
`public` functions are `PartOne` and `PartTwo`, the shared readers in
[`Input`](../Input/input.bs) (`Lines`, `Groups`, `Ints`), and eight functions the day tests call by
name: Day 2's `Distances` and `Furthest`, Day 3's `Counts` and `CountsTurned`, Day 4's `Fewest`,
Day 6's `Where`, and Day 7's `Shovel` and `Find`. The `.beam` export lists, read with `beam_lib`, show no
helper exported: besides those, only `module_info`, `bs@type_atoms/0` and the tests (`PartOne_test/0`
and `PartTwo_test/0` in every day, and Day 7's `Knot_test/0` and `Agrees_test/0`). Each of the eight
runs once per part, outside the inner loops, so being exported costs them nothing measurable. Day 7's
elimination loop (`Enter`, `Reduced`, `Cancel` and the rest) is all `private`.

That matters because of [`aoc/bench`](../../bench/README.md). Its "beam-sharp is ~20% slower"
measurement dates from before B# had `private`, when every function was exported. Research 39
([`39-emitted-code-quality.md`](../../../wayfinder/research/39-emitted-code-quality.md)) found that
exporting the hot loop `Spin` cost it the type annotations Erlang's own loop gets, because the BEAM
optimiser assumes nothing about an exported function's arguments. It did not establish that this
caused the 20%: on x86_64 neither the all-exported August build nor today's build was more than
about 2% behind Erlang. The 20% was recorded on Apple Silicon, and research 39 had no arm64
machine, so the gap has not been re-measured where it was seen.

---

## Reproducing

```bash
# Synthetic inputs (default, 11 runs + 2 warmup per part):
aoc/2026/comparisons/run.sh

# Match the 15-run measurement above:
aoc/2026/comparisons/run.sh --runs 15

# Run against your real AoC 2026 inputs (requires Day01..Day07/input.txt and Day06/pins.txt):
aoc/2026/comparisons/run.sh --real --runs 15
```
