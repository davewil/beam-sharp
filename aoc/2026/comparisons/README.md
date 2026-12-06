# Advent of Code 2026 — Five-Language Comparison & Benchmarks (Days 1–6)

**B#, Elixir, Go, TypeScript, and Python** solving Advent of Code 2026 Days 1–6 (Parts 1 & 2) using
the **same algorithms** across all five languages, cross-verified for identical outputs and
benchmarked in-process.

## What is compared (and fairness rules)

- **Same algorithm across all five languages.** Each implementation follows the exact approach of
  the B# solutions in [`../Day01/`](../Day01/day01.bs)–[`../Day06/`](../Day06/day06.bs) — for
  example, Day 3 enumerates row/all pairs against a set, Day 4 checks `size(asked) == size(used)`
  without early-exit shortcuts, Day 5 runs breadth-first search with the 4-digit cap, and Day 6
  peels rings and solves Part 2 via two corner BFS passes plus all eight dihedral transforms.
- **No startup or compile time inside the timings.** B# (`bsc`), Elixir (`elixirc`), and Go
  (`go build`) are compiled ahead of time; TypeScript is strictly type-checked (`tsc --noEmit`) and
  loaded once on Node v26 before timing begins; Python imports happen before timing begins.
- **Every answer is checked first.** [`run.sh`](run.sh) fails if any of the five languages disagrees
  on any of the 12 answers.
- **Clean BEAM heaps.** Following [`../../bench/fib/fibbench.erl`](../../bench/fib/fibbench.erl),
  every timed B# and Elixir iteration runs in a fresh BEAM process so garbage from one run never
  spills into the next.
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
| Day 01 P1 | 3.99 | 2.02 | **0.37** | 1.30 | 2.20 | 1.98× | 10.72× |
| Day 01 P2 | 4.01 | 1.78 | **0.29** | 1.06 | 1.04 | 2.25× | 13.82× |
| Day 02 P1 | 0.23 | 0.17 | **0.05** | 0.32 | 0.35 | 1.36× | 4.44× |
| Day 02 P2 | 1.31 | 0.80 | **0.19** | 0.56 | 0.57 | 1.63× | 6.91× |
| Day 03 P1 | 2.06 | 0.68 | **0.16** | 0.33 | 0.58 | 3.01× | 12.65× |
| Day 03 P2 | 6.84 | 4.66 | **1.66** | 4.90 | 7.77 | 1.47× | 4.12× |
| Day 04 P1 | 27.80 | 29.28 | 14.64 | **13.37** | 28.23 | **0.95×** | 2.08× |
| Day 04 P2 | 130.77 | 136.36 | 24.92 | **22.34** | 60.95 | **0.96×** | 5.85× |
| Day 05 P1 | 0.24 | 0.17 | **0.07** | 0.12 | 0.14 | 1.37× | 3.44× |
| Day 05 P2 | 39.26 | 34.00 | **5.24** | 7.79 | 29.28 | 1.15× | 7.49× |
| Day 06 P1 | 28.11 | 27.50 | **6.75** | 11.95 | 31.60 | 1.02× | 4.17× |
| Day 06 P2 | 27.11 | 22.96 | **4.43** | 6.04 | 11.42 | 1.18× | 6.12× |
| **TOTAL** | **271.70** | **260.39** | **58.77** | **70.07** | **174.13** | **1.04×** | **4.62×** |

### Minimum execution time (ms)

| Task | B# | Elixir | Go | TypeScript | Python | B# / Elixir | B# / Fastest |
|---|---:|---:|---:|---:|---:|---:|---:|
| Day 01 P1 | 3.75 | 1.77 | **0.26** | 0.91 | 1.01 | 2.11× | 14.24× |
| Day 01 P2 | 3.80 | 1.61 | **0.24** | 0.82 | 0.95 | 2.35× | 15.66× |
| Day 02 P1 | 0.17 | 0.14 | **0.04** | 0.11 | 0.30 | 1.17× | 4.22× |
| Day 02 P2 | 1.22 | 0.69 | **0.14** | 0.44 | 0.52 | 1.76× | 8.69× |
| Day 03 P1 | 1.83 | 0.54 | **0.14** | 0.30 | 0.53 | 3.39× | 12.97× |
| Day 03 P2 | 6.41 | 4.44 | **1.39** | 2.58 | 6.88 | 1.45× | 4.60× |
| Day 04 P1 | 25.45 | 26.99 | 12.82 | **12.70** | 26.49 | **0.94×** | 2.00× |
| Day 04 P2 | 124.66 | 127.17 | 21.28 | **20.77** | 55.54 | **0.98×** | 6.00× |
| Day 05 P1 | 0.20 | 0.14 | **0.06** | 0.07 | 0.11 | 1.46× | 3.33× |
| Day 05 P2 | 37.89 | 32.26 | **4.50** | 5.89 | 26.20 | 1.17× | 8.42× |
| Day 06 P1 | 27.29 | 25.23 | **5.89** | 9.71 | 29.16 | 1.08× | 4.63× |
| Day 06 P2 | 25.84 | 21.07 | **3.76** | 4.96 | 10.12 | 1.23× | 6.87× |
| **TOTAL** | **258.50** | **242.06** | **50.53** | **59.26** | **157.80** | **1.07×** | **5.12×** |

---

## What the numbers actually show

### 1. B# vs Elixir on the same BEAM VM: **1.04× total median (virtual parity)**

Across all 12 workloads combined, B# finishes in **271.70 ms** vs Elixir's **260.39 ms** — within
4% of idiomatic Elixir on the exact same OTP 29 runtime. Every individual outlier has a concrete
explanation in the emitted code:

- **Day 4 (B# beats Elixir: 0.95× / 0.96×):** B#'s `Set.FromList` lowers directly to
  `maps:from_keys(Xs, [])` ([`bs_emit.erl`](../../../compiler/src/bs_emit.erl#L2226-L2228)) and
  `Map.Size` to `map_size/1`, avoiding the `%MapSet{}` wrapper struct overhead Elixir pays inside
  `MapSet.new/2`.
- **Day 2 P2 (B# is 1.63× Elixir):** B#'s `Enum.SortBy` lowers to
  `lists:sort(fun(A, B) -> Key(A) =< Key(B) end, Xs)`
  ([`bs_emit.erl`](../../../compiler/src/bs_emit.erl#L2219-L2221)), invoking the key lambda
  $O(N \log N)$ times during sorting. Elixir's `Enum.sort_by/2` uses a Schwartzian transform
  (decorate–sort–undecorate), calling the key function $O(N)$ times.
- **Day 3 P1 (B# is 3.01× Elixir):** [`day03.bs`](../Day03/day03.bs#L42) writes
  `for int a in Cols(row) for int b in Cols(row) when b > a`, which re-parses `Cols(row)` on every
  outer `a` and materialises the full edge list before `List.Filter`. Elixir precomputes `row_cols`
  once and counts via `Enum.reduce`.
- **Day 1 (B# is ~2.0–2.25× Elixir):** [`Input.Ints`](../Input/input.bs) validates UTF-8 via
  `ValidateAs<string>`, splits keeping empty pieces then filters them, and folds with a `Map.Update`
  closure per line; Elixir uses `String.split("\n", trim: true)` and `Enum.frequencies/1`.
- **Days 5 & 6 (1.02×–1.18× Elixir):** On graph peeling, BFS, and button-press search — the
  heaviest Days 5–6 workloads — B# tracks Elixir closely.

### 2. BEAM vs native / JIT / interpreted runtimes

- **Go (`58.77 ms` total median)** is fastest overall — ~4.6× faster than B#/Elixir — thanks to
  ahead-of-time native codegen, unboxed structs/slices, and in-place mutation.
- **TypeScript on Node v26 / V8 (`70.07 ms`)** tracks within 1.19× of Go, and slightly edges Go on
  Day 4 (`13.37 ms` / `22.34 ms` vs `14.64 ms` / `24.92 ms`). Because JS/TS lacks value-equality
  tuples in `Set`, packing `(slot, colour)` into a single integer key (`slot * 8 + colour`) makes
  V8's `Set<number>` faster than Go's 2-word `map[slotColour]struct{}`.
- **Python 3.14 (`174.13 ms`)** sits between V8 and BEAM overall (~1.5× faster than B#/Elixir in
  total, mostly on Day 4 P2 where CPython's mutable `set` avoids persistent map copies). B# beats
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
