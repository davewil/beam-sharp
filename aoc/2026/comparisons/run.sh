#!/usr/bin/env bash
# Build, verify, and benchmark all five AoC 2026 Day 1-7 implementations:
#   B#, Elixir, Go, Python, and TypeScript.
#
# Usage:
#   aoc/2026/comparisons/run.sh [--runs N] [--inputs DIR | --real] [--json OUT.json]

set -euo pipefail

COMP_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AOC_DIR="$(cd "$COMP_DIR/.." && pwd)"
ROOT="$(cd "$AOC_DIR/../.." && pwd)"
BSC="$ROOT/compiler/_build/default/bin/bsc"

RUNS=11
INPUT_DIR=""
USE_REAL=0
JSON_OUT=""

while [ $# -gt 0 ]; do
  case "$1" in
    --runs)   RUNS="$2"; shift 2 ;;
    --inputs) INPUT_DIR="$2"; shift 2 ;;
    --real)   USE_REAL=1; shift ;;
    --json)   JSON_OUT="$2"; shift 2 ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
done

if [ ! -x "$BSC" ]; then
  echo "No compiler at $BSC. Build it first: (cd compiler && rebar3 escriptize)" >&2
  exit 1
fi

TMPD="$(mktemp -d)"
trap 'rm -rf "$TMPD"' EXIT

if [ "$USE_REAL" -eq 1 ]; then
  INPUT_DIR="$AOC_DIR"
  for d in 01 02 03 04 05 06 07; do
    if [ ! -s "$INPUT_DIR/Day$d/input.txt" ]; then
      echo "Missing real input: $INPUT_DIR/Day$d/input.txt" >&2
      exit 1
    fi
  done
  if [ ! -s "$INPUT_DIR/Day06/pins.txt" ]; then
    echo "Missing real Day 6 pins: $INPUT_DIR/Day06/pins.txt" >&2
    exit 1
  fi
  INPUT_LABEL="real ($INPUT_DIR)"
elif [ -n "$INPUT_DIR" ]; then
  INPUT_LABEL="custom ($INPUT_DIR)"
else
  INPUT_DIR="$TMPD/inputs"
  python3 "$COMP_DIR/gen_inputs.py" "$INPUT_DIR"
  INPUT_LABEL="synthetic (seeded, gen_inputs.py)"
fi

echo "==> Inputs: $INPUT_LABEL"
echo "==> Runs per part: $RUNS (+ 2 warmup runs)"

# 1. Build B#
echo "==> Compiling B# (Days 1-7 + harness)..."
BS_EBIN="$TMPD/bs_ebin"
mkdir -p "$BS_EBIN"
for d in Day01 Day02 Day03 Day04 Day05 Day06 Day07; do
  "$BSC" --src-root "$AOC_DIR" -o "$BS_EBIN" "$AOC_DIR/$d"
done
erlc -o "$BS_EBIN" "$COMP_DIR/bsharp/bench_bs.erl"

# 2. Build Elixir
echo "==> Compiling Elixir (Days 1-7 + harness)..."
EX_EBIN="$TMPD/ex_ebin"
mkdir -p "$EX_EBIN"
elixirc --ignore-module-conflict -o "$EX_EBIN" \
  "$COMP_DIR"/elixir/day01.ex \
  "$COMP_DIR"/elixir/day02.ex \
  "$COMP_DIR"/elixir/day03.ex \
  "$COMP_DIR"/elixir/day04.ex \
  "$COMP_DIR"/elixir/day05.ex \
  "$COMP_DIR"/elixir/day06.ex \
  "$COMP_DIR"/elixir/day07.ex \
  "$COMP_DIR"/elixir/bench_ex.ex >/dev/null

# 3. Build Go
echo "==> Compiling Go (Days 1-7 + harness)..."
GO_BIN="$TMPD/go_bench"
(cd "$COMP_DIR/go" && GOCACHE="$TMPD/gocache" go build -o "$GO_BIN" .)

# 4. Type-check TypeScript
echo "==> Type-checking TypeScript (strict)..."
tsc -p "$COMP_DIR/ts/tsconfig.json"

# 5. Run all five harnesses
echo "==> Running benchmarks..."
OUT_BS="$TMPD/bs.json"
OUT_EX="$TMPD/ex.json"
OUT_GO="$TMPD/go.json"
OUT_TS="$TMPD/ts.json"
OUT_PY="$TMPD/py.json"

erl -noshell -noinput -pa "$BS_EBIN" -s bench_bs main "$INPUT_DIR" "$RUNS" > "$OUT_BS"
elixir -pa "$EX_EBIN" -e "Comp.Bench.main([\"$INPUT_DIR\", \"$RUNS\"])" > "$OUT_EX"
"$GO_BIN" "$INPUT_DIR" "$RUNS" > "$OUT_GO"
node "$COMP_DIR/ts/bench.ts" "$INPUT_DIR" "$RUNS" > "$OUT_TS"
python3 -B "$COMP_DIR/python/bench.py" "$INPUT_DIR" "$RUNS" > "$OUT_PY"

# 6. Cross-verify answers and print summary tables
python3 - "$OUT_BS" "$OUT_EX" "$OUT_GO" "$OUT_TS" "$OUT_PY" "$JSON_OUT" <<'PYEOF'
import json
import sys
from pathlib import Path

files = sys.argv[1:6]
json_out = sys.argv[6]

data = [json.loads(Path(f).read_text(encoding="utf-8")) for f in files]
langs = [d["lang"] for d in data]

# Index by (day, part) -> {lang: entry}
grid: dict[tuple[int, int], dict[str, dict]] = {}
for d in data:
    lang = d["lang"]
    for r in d["results"]:
        grid.setdefault((r["day"], r["part"]), {})[lang] = r

# Verify exact agreement across all 5 languages
mismatches = []
for (day, part), by_lang in sorted(grid.items()):
    answers = {lang: entry["answer"] for lang, entry in by_lang.items()}
    if len(set(answers.values())) != 1:
        mismatches.append((day, part, answers))

if mismatches:
    print("\nANSWER MISMATCH DETECTED!", file=sys.stderr)
    for day, part, answers in mismatches:
        print(f"  Day {day:02d} Part {part}: {answers}", file=sys.stderr)
    sys.exit(1)

print(f"\nAll 5 languages agree on all {len(grid)} answers:")
for (day, part), by_lang in sorted(grid.items()):
    ans = by_lang["B#"]["answer"]
    print(f"  Day {day:02d} P{part}: {ans}")

def print_table(metric: str, title: str) -> None:
    print(f"\n=== {title} ({metric}, ms) ===")
    header = f"{'Task':<10} " + " ".join(f"{l:>11}" for l in langs) + f" {'B#/Elixir':>10} {'B#/Fastest':>11}"
    print(header)
    print("-" * len(header))
    totals = {l: 0.0 for l in langs}
    for (day, part), by_lang in sorted(grid.items()):
        vals = [by_lang[l][metric] for l in langs]
        for l, v in zip(langs, vals):
            totals[l] += v
        bs_v = by_lang["B#"][metric]
        ex_v = by_lang["Elixir"][metric]
        best = min(vals)
        row = f"Day {day:02d} P{part}  " + " ".join(f"{v:>11.2f}" for v in vals)
        row += f" {bs_v / ex_v:>9.2f}x {bs_v / best:>10.2f}x"
        print(row)
    print("-" * len(header))
    best_tot = min(totals.values())
    row = f"{'TOTAL':<10} " + " ".join(f"{totals[l]:>11.2f}" for l in langs)
    row += f" {totals['B#'] / totals['Elixir']:>9.2f}x {totals['B#'] / best_tot:>10.2f}x"
    print(row)

print_table("med_ms", "Median execution time")
print_table("min_ms", "Minimum execution time")

if json_out:
    Path(json_out).write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")
PYEOF
