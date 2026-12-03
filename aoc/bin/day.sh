#!/usr/bin/env bash
#
# Run one day the way `go test` and then `go run` would: every test against
# the puzzle's worked example, then each part against your input.
#
#   aoc/bin/day.sh YEAR DAY
#
# A TEST is a public function of the day's module that takes no arguments and
# whose name ends `_test`. It passes by returning and fails by crashing. That
# is the shape EUnit finds (ticket 121), so the day is compiled and its module
# is handed to EUnit, which finds the tests, runs each and reports the ones
# that crashed. A test added to the module is run without this script being
# told about it.
#
# The tests are run with the day's directory as the working directory, so a
# test names the worked example it reads by file name alone: "example.txt", or
# "example2.txt" where part two comes with an example of its own. A test whose
# file is missing crashes with OTP's `enoent`, which does not say which file.
#
# WHAT IS STILL DONE HERE. `bsc` has no command that hands a module to a
# runner, so this script compiles the day and starts `erl` on what was
# written. And EUnit calls two things green that are not. A function named
# `..._test` that takes an argument is never run and never mentioned, and a
# module with no test at all gets "There were no tests to run" and `ok`. Both
# are reported below and fail the run.
#
# Exits 1 if a test failed or was not run, if the module has no test, or if a
# part crashed, and 0 otherwise. A part that is not written yet, or whose
# input has not been fetched, is reported and is not a failure.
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

# Compile once on its own, so a compile error is printed once, and the beams
# are there for EUnit to load.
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

# What `erl` is asked to do with the day's module. Its name and its directory
# come after `-extra`. Every export named `..._test` is looked at first, because
# EUnit says nothing of one that takes an argument, and answers `ok` for a
# module where it found no test.
#
# The working directory is set in here and not by a `cd` before `erl`. A
# version manager picks an Erlang by the directory a command is started in, so
# after a `cd` the tests could run on a different Erlang from the one that
# compiled them. Seen with mise: OTP 28 inside this repository, 29 outside it.
RUNNER='
  [Name, Dir] = init:get_plain_arguments(),
  ok = file:set_cwd(Dir),
  M = list_to_atom(Name),
  Named = [{F, A} || {F, A} <- M:module_info(exports), lists:suffix("_test", atom_to_list(F))],
  NotRun = [F || {F, A} <- Named, A > 0],
  [io:format("  NOT RUN  ~s takes an argument, and EUnit runs a test that takes none~n", [F]) || F <- NotRun],
  Ran = case [F || {F, 0} <- Named] of
          [] -> io:format("  none: the module has no test, a public function of no arguments named ..._test~n"), error;
          _ -> eunit:test(M)
        end,
  halt(case {Ran, NotRun} of {ok, []} -> 0; _ -> 1 end).'

echo "tests, against the worked examples"
if ! erl -noshell -noinput -pa "$out" -eval "$RUNNER" -extra "$(basename "$mod")" "$mod"; then
  failed=1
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
