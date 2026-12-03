#!/usr/bin/env bash
#
# Run one day the way `go test` and then `go run` would: every test against
# the puzzle's worked example, then each part against your input.
#
#   aoc/bin/day.sh YEAR DAY
#
# A TEST is any public function of the day's module whose name starts `Test`.
# It is handed the path of example.txt and passes when it answers `:pass`.
# Part two often comes with a worked example of its own, so a test whose name
# ends `Two` is handed example2.txt when the day has one. A test does not pick
# the file itself, because it is given a file's path and not the day's
# directory. Given the directory as a `string` it could: `$"{dir}/example2.txt"`
# builds the path.
# `bsc --api` is what lists them, so a test added to the module is run without
# this script being told about it.
#
# THIS SCRIPT IS A WORKAROUND. Ticket 24 says any BEAM runner runs a B# test,
# and EUnit does find one that takes no arguments and is named `Sum_test`
# (ticket 121). These tests are not that shape: each takes a path and returns
# a verdict, and a failing one still exits 0 from `bsc`, because to the
# compiler it is a function that returned a tuple. So finding the tests,
# running each and turning `(:fail, ...)` into a red exit status is all done
# in shell, below.
#
# Exits 1 if a test failed or could not be run, or if a part crashed, and 0
# otherwise. A part that is not written yet, or whose input has not been
# fetched, is reported and is not a failure.
#
# aoc/bin/test-tooling.sh tests this script.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
BSC="$ROOT/compiler/_build/default/bin/bsc"

usage() {
  echo "usage: aoc/bin/day.sh YEAR DAY" >&2
  exit 2
}

if [ $# -ne 2 ]; then usage; fi
if ! [[ "$1" =~ ^20[0-9][0-9]$ ]]; then usage; fi
if ! [[ "$2" =~ ^[0-9][0-9]?$ ]]; then usage; fi

year="$1"
day=$((10#$2))
src="$ROOT/aoc/$year"
mod="$src/$(printf 'Day%02d' "$day")"

if [ ! -x "$BSC" ]; then
  echo "No compiler at compiler/_build/default/bin/bsc." >&2
  echo "Build it: (cd compiler && rebar3 escriptize)" >&2
  exit 1
fi
if [ ! -d "$mod" ]; then
  echo "No module at ${mod#"$ROOT"/}." >&2
  exit 1
fi

out="$(mktemp -d)"
trap 'rm -rf "$out"' EXIT

# Compile once on its own, so a compile error is printed once and not once
# per test.
if ! "$BSC" --src-root "$src" -o "$out" "$mod"; then exit 1; fi

# Every public function of the module, one name per line. A line of `--api`
# is a type and then `Name(parameter types)`, or `Name<T>(...)` for a function
# with a type parameter. A function's name starts with a capital and is
# followed by `(` or `<...>(`, which no type inside the parentheses is.
names="$("$BSC" --src-root "$src" --api "$mod" |
  sed -n 's/^.* \([A-Z][A-Za-z0-9_]*\)\(<[^(]*>\)\{0,1\}(.*$/\1/p')"

# call FUNCTION FILE — run one public function on one file's path. Prints what
# `bsc` printed and ends as `bsc` ended, so a crash is told from an answer.
call() {
  "$BSC" --src-root "$src" -o "$out" "$mod" "$1" "\"$2\"" 2>&1
}

failed=0

echo "tests, against the worked examples"
tests="$(grep '^Test' <<<"$names" || true)"
if [ -z "$tests" ]; then
  echo "  none: the module has no public function named Test..."
  failed=1
elif [ ! -s "$mod/example.txt" ]; then
  echo "  not run: there is no example.txt. Copy the worked example out of puzzle.md."
  failed=1
else
  for t in $tests; do
    example="example.txt"
    if [[ "$t" == *Two ]] && [ -s "$mod/example2.txt" ]; then example="example2.txt"; fi
    got="$(call "$t" "$mod/$example" || true)"
    if [ "$got" = ":pass" ]; then
      echo "  pass  $t  ($example)"
    else
      echo "  FAIL  $t  ($example)  $got"
      failed=1
    fi
  done
fi

# part LABEL FUNCTION — one part's answer for input.txt.
part() {
  local got
  if ! grep -qx "$2" <<<"$names"; then
    echo "  $1: not written yet"
  elif got="$(call "$2" "$mod/input.txt")"; then
    echo "  $1: $got"
  else
    echo "  $1: CRASHED  $got"
    failed=1
  fi
}

echo "answers, against input.txt"
if [ -s "$mod/input.txt" ]; then
  part "part one" PartOne
  part "part two" PartTwo
else
  echo "  not run: there is no input.txt. Fetch it: aoc/bin/fetch.sh $year $day"
fi

exit "$failed"
