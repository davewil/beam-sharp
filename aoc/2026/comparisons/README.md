# Advent of Code 2026 — Five-Language Comparison & Benchmarks (Days 1–6)

**B#, Elixir, Go, TypeScript, and Python** solving Advent of Code 2026 Days 1–6 (Parts 1 & 2) using
the **same algorithms** across all five languages, cross-verified for identical outputs and
benchmarked in-process.

## What is compared (and fairness rules)

- **Same algorithm across all five languages.** Each implementation follows the algorithm of
  the B# solutions in [`../Day01/`](../Day01/day01.bs)–[`../Day06/`](../Day06/day06.bs) — for
  example, Day 3 enumerates row/all pairs against a set, Day 4 checks `size(asked) == size(used)`
  without early-exit shortcuts, Day 5 runs breadth-first search with the 4-digit cap, and Day 6
  peels rings and solves Part 2 via two corner BFS passes plus all eight dihedral transforms.
  Within that algorithm each port is written idiomatically, so a port may hoist or fuse a step the
  B# version repeats; where that moves a number, the analysis below says so (Day 1, Day 3).
- **No startup or compile time inside the timings.** B# (`bsc`), Elixir (`elixirc`), and Go
  (`go build`) are compiled ahead of time; TypeScript is strictly type-checked (`tsc --noEmit`) and
  loaded once on Node v26 before timing begins; Python imports happen before timing begins.
- **Each timing is one whole part.** Every language times the same call, `part(path)`: reading the
  input file, parsing it and solving, after two untimed warm-up calls. Reading and parsing are
  inside every number, in every language.
- **Every answer is checked first.** [`run.sh`](run.sh) fails if any of the five languages disagrees
  on any of the 12 answers.
- **Clean BEAM heaps.** Following [`../../bench/fib/fibbench.erl`](../../bench/fib/fibbench.erl),
  every timed B# and Elixir iteration runs in a fresh BEAM process so garbage from one run never
  spills into the next (an Erlang process inside one VM, not a new VM). Go, Python and
  TypeScript have no equivalent: their iterations share one heap.
- **Reproducible synthetic inputs (real inputs supported too).** Because real AoC 2026 inputs are
  not committed to this repository, [`gen_inputs.py`](gen_inputs.py) generates seeded inputs
  matching the exact formats and scales of Days 1–6. Pass `--real` to [`run.sh`](run.sh) to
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

---

## Code size & ergonomics

Non-blank, non-comment source lines (excluding docstrings and harness files):

| Day | B# | Python | Elixir | TypeScript | Go |
|---|---:|---:|---:|---:|---:|
| Day 01 | 15 | 15 | 22 | 24 | 53 |
| Day 02 | 26 | 23 | 28 | 49 | 71 |
| Day 03 | 36 | 46 | 58 | 95 | 108 |
| Day 04 | 29 | 28 | 34 | 58 | 77 |
| Day 05 | 49 | 70 | 61 | 93 | 159 |
| Day 06 | 100 | 98 | 97 | 135 | 221 |
| **Total** | **255** | **280** | **300** | **454** | **689** |

*(B# also shares 17 code lines in [`../Input/input.bs`](../Input/input.bs) across all six days,
bringing its combined total to 272 lines — still shorter than Python and Elixir while statically
typed and exhaustiveness-checked.)*

### Language & idiom highlights (Days 1–6)

- **Day 1 (frequency tally & ranking):** B# and Elixir read as straight top-to-bottom pipelines
  (`|>`). Python is equally short via `collections.Counter`. Go needs a helper struct (`idCount`),
  manual map-to-slice materialisation, and `slices.SortFunc`.
- **Day 2 (colour stream & wrap distance):** B# and Elixir parse bytes directly via binary clause
  heads (`(<<"r", rest>>) -> ...`) with an explicit catch-all error clause. Go and TypeScript loop
  over byte/character indices.
- **Day 3 (grid squares & rotated squares):** B#'s list comprehensions with `Enum.WithIndex` and
  tuple-keyed `set<(int, int)>` take 36 lines. Python needs 46 lines with tuple sets. Go uses a
  value-type `point` struct key (`map[point]struct{}`). TypeScript has no value-equality tuple keys
  in `Set`, so it packs `(r, c)` into a safe integer key to avoid per-lookup string allocations.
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

## Benchmarks (all 5 languages, Days 1–6)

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
- **Day 3 P1 (B# is 3.36× Elixir):** [`day03.bs`](../Day03/day03.bs#L42) writes
  `for int a in Cols(row) for int b in Cols(row) when b > a`, which re-parses `Cols(row)` on every
  outer `a` and materialises the full edge list before `List.Filter`. Elixir precomputes `row_cols`
  once and counts via `Enum.reduce`.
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

## Reproducing

```bash
# Synthetic inputs (default, 11 runs + 2 warmup per part):
aoc/2026/comparisons/run.sh

# Match the 15-run measurement above:
aoc/2026/comparisons/run.sh --runs 15

# Run against your real AoC 2026 inputs (requires Day01..Day06/input.txt and Day06/pins.txt):
aoc/2026/comparisons/run.sh --real --runs 15
```
