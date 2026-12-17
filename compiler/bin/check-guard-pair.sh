#!/usr/bin/env bash
#
# AN EXACTLY OPPOSITE GUARD PAIR COVERS EVERY CASE, AND NOTHING WIDER DOES.
#
# Ticket 137: two clauses with identical heads, whose guards are one comparison
# and its exact opposite over the same two operands, count as one clause with no
# guard. The program it was decided on is a ledger, `Standing(balance, limit)`
# with `balance >= limit` and then `balance < limit`, and P1 runs it.
#
# WHY THE NEGATIVES ARE EACH A DIFFERENT WRONG RULE. A pass that credited every
# guarded clause would pass P1; so would one that read the guards as numbers.
# Each negative is the program a plausible-but-wrong rule would accept:
#
#   P3  a < b / a == b / a > b    covers every case, but no two are opposites:
#                                 a rule that unions the guards accepts it
#   P4  a % b == 0 / a % b != 0   opposites, over an operand that can FAIL:
#                                 with b = 0 both guards fail, and the function
#                                 the checker called exhaustive crashes
#   P5  a >= b / b > a            the opposite with its operands swapped; the
#                                 decision says the same two operands, so this
#                                 stays refused until David says otherwise
#   P6  the pair as switch arms   ticket 137 decided clauses; arms walk a
#                                 different path and are an open question
#   P7  [x, y, ..r] / [y, x, ..r] heads that match the same values but are
#                                 written differently: list elements share one
#                                 path, so a rule comparing what heads MATCH
#                                 accepts it, and [-1, 5] reaches no clause
#   P8  n >= 5 / n < 5 over       an ordering against an int literal is emitted
#       int | :none               with is_integer/1, so :none fails both guards
#
# WHY P2 HAS A CLAUSE BETWEEN THE PAIR AND ONE AFTER IT. Credit belongs on the
# LATER clause of the pair. Credited at the earlier one, the clause between the
# two is reported unreachable while it is plainly reached: `Grade(0, 5)` is
# `:absent`. The clause after the pair is the proof the credit is real: it must
# be reported unreachable, which nothing before F92 did.

set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BSC="$HERE/_build/default/bin/bsc"

LATER="warning: clause 4 of Grade is unreachable"
BETWEEN="clause 2 of Grade is unreachable"

# ---------------------------------------------------------------------------
# judge — the gate's whole opinion, driven by --self-test against fixtures.
# ---------------------------------------------------------------------------
judge() {
  local dir="$1" p1 p2 p3 p4 p5 p6 p7 p8
  p1="$(cat "$dir/P1.out")"; p2="$(cat "$dir/P2.out")"; p3="$(cat "$dir/P3.out")"
  p4="$(cat "$dir/P4.out")"; p5="$(cat "$dir/P5.out")"; p6="$(cat "$dir/P6.out")"
  p7="$(cat "$dir/P7.out")"; p8="$(cat "$dir/P8.out")"

  ## EXACT: a refusal of this program contains neither line, but a substring
  ## match against a diagnostic is this repo's oldest gate defect.
  [ "$p1" = '"over"' ] || echo "P1: the ledger did not compile and answer \"over\" for 100 against 100 (got '$p1')"

  case "$p2" in
    *"$BETWEEN"*) echo "P2: the clause BETWEEN the pair was reported unreachable — the credit landed on the earlier clause (got '$p2')" ;;
  esac
  case "$p2" in
    *"$LATER"*) ;;
    *) echo "P2: the clause after the pair was not reported unreachable — the pair is not credited (got '$p2')" ;;
  esac
  ## EXACT on the last line: the run's own answer, not text that ends with it.
  [ "$(printf '%s\n' "$p2" | tail -n 1)" = ":absent" ] ||
    echo "P2: Grade(0, 5) did not run to :absent (got '$p2')"

  case "$p3" in
    *"Order is not exhaustive"*) ;;
    *) echo "P3: a three-way split over two names was accepted — no two of its guards are opposites (got '$p3')" ;;
  esac
  case "$p4" in
    *"Even is not exhaustive"*) ;;
    *) echo "P4: opposites over \`a % b\` were accepted — with b = 0 both guards fail (got '$p4')" ;;
  esac
  case "$p5" in
    *"Max is not exhaustive"*) ;;
    *) echo "P5: the opposite with swapped operands was accepted — ticket 137 decided the same two operands (got '$p5')" ;;
  esac
  case "$p6" in
    *"this switch in Standing is not exhaustive"*) ;;
    *) echo "P6: the pair as switch arms was accepted — ticket 137 decided clauses, and arms are an open question (got '$p6')" ;;
  esac
  case "$p7" in
    *"Go is not exhaustive"*) ;;
    *) echo "P7: list heads written differently were accepted — x is a different element in each (got '$p7')" ;;
  esac
  case "$p8" in
    *"Go is not exhaustive"*) ;;
    *) echo "P8: an ordering against an int literal over int | :none was accepted — is_integer/1 fails both guards on :none (got '$p8')" ;;
  esac
}

probe() {
  local dir="$1"
  mkdir -p "$dir/Ledger" "$dir/Exam" "$dir/Cmp" "$dir/Div" "$dir/Swap" "$dir/Arm" "$dir/Lst" "$dir/Opt"
  printf 'module Ledger\n\npublic string Standing(int balance, int limit)\nStanding(balance, limit) when balance >= limit -> "over"\nStanding(balance, limit) when balance < limit  -> "ok"\n' > "$dir/Ledger/ledger.bs"
  printf 'module Exam\n\npublic atom Grade(int score, int pass)\nGrade(score, pass) when score >= pass -> :pass\nGrade(0, _) -> :absent\nGrade(score, pass) when score < pass -> :fail\nGrade(_, _) -> :never\n' > "$dir/Exam/exam.bs"
  printf 'module Cmp\n\npublic atom Order(int a, int b)\nOrder(a, b) when a < b  -> :lt\nOrder(a, b) when a == b -> :eq\nOrder(a, b) when a > b  -> :gt\n' > "$dir/Cmp/cmp.bs"
  printf 'module Div\n\npublic atom Even(int a, int b)\nEven(a, b) when a %% b == 0 -> :yes\nEven(a, b) when a %% b != 0 -> :no\n' > "$dir/Div/div.bs"
  printf 'module Swap\n\npublic int Max(int a, int b)\nMax(a, b) when a >= b -> a\nMax(a, b) when b > a  -> b\n' > "$dir/Swap/swap.bs"
  printf 'module Arm\n\npublic string Standing(int balance, int limit)\nStanding(balance, limit) -> balance switch {\n    b when b >= limit => "over",\n    b when b < limit  => "ok"\n}\n' > "$dir/Arm/arm.bs"
  printf 'module Lst\n\npublic atom Go(list<int> xs)\nGo([]) -> :empty\nGo([_]) -> :one\nGo([x, y, ..r]) when x > 0 -> :first\nGo([y, x, ..r]) when x <= 0 -> :second\n' > "$dir/Lst/lst.bs"
  printf 'module Opt\n\ntype N = int | :none\n\npublic atom Go(N n)\nGo(n) when n >= 5 -> :big\nGo(n) when n < 5 -> :small\n' > "$dir/Opt/opt.bs"
  ( cd "$dir"
    "$BSC" Ledger Standing 100 100 > P1.out 2>&1 || true
    "$BSC" Exam Grade 0 5          > P2.out 2>&1 || true
    "$BSC" Cmp Order 1 2           > P3.out 2>&1 || true
    "$BSC" Div Even 4 0            > P4.out 2>&1 || true
    "$BSC" Swap Max 1 2            > P5.out 2>&1 || true
    "$BSC" Arm Standing 1 2        > P6.out 2>&1 || true
    "$BSC" Lst Go '[-1, 5]'        > P7.out 2>&1 || true
    "$BSC" Opt Go none             > P8.out 2>&1 || true )
}

# ---------------------------------------------------------------------------
# --self-test — eight defects and one correct form.
#
#   unbuilt   the pair is refused, as before F92
#   early     the credit lands on the earlier clause of the pair
#   union     every guarded clause is credited: the three-way split passes
#   failing   any operand is read, so `a % b` is credited and crashes on b = 0
#   swapped   the mirrored opposite is credited, undecided
#   arms      the switch walk was given the credit too, undecided
#   matched   heads compared by what they match: the list pair crashes
#   kinded    the int-literal ordering credited: :none crashes
# ---------------------------------------------------------------------------
if [ "${1:-}" = "--self-test" ]; then
  W="$(mktemp -d)"; trap 'rm -rf "$W"' EXIT
  fail=0
  OK1='"over"'
  OK2="Exam/exam.bs:7:1: warning: clause 4 of Grade is unreachable
  every value it matches is matched by an earlier clause.
:absent"
  NO1='Ledger/ledger.bs:3:15: error: Standing is not exhaustive
  no clause matches:
    Standing(n, n2) -> ...'
  NO2=':absent'
  EARLY2="Exam/exam.bs:5:1: warning: clause 2 of Grade is unreachable
  every value it matches is matched by an earlier clause.
$OK2"
  OK3='Cmp/cmp.bs:3:13: error: Order is not exhaustive'
  OK4='Div/div.bs:3:13: error: Even is not exhaustive'
  OK5='Swap/swap.bs:3:12: error: Max is not exhaustive'
  OK6='Arm/arm.bs:4:37: error: this switch in Standing is not exhaustive'
  OK7='Lst/lst.bs:3:13: error: Go is not exhaustive'
  OK8='Opt/opt.bs:5:13: error: Go is not exhaustive'
  CRASH='crashed: error:function_clause'
  stub() {
    mkdir -p "$W/$1"
    printf '%s' "$2" > "$W/$1/P1.out"; printf '%s' "$3" > "$W/$1/P2.out"
    printf '%s' "$4" > "$W/$1/P3.out"; printf '%s' "$5" > "$W/$1/P4.out"
    printf '%s' "$6" > "$W/$1/P5.out"; printf '%s' "$7" > "$W/$1/P6.out"
    printf '%s' "$8" > "$W/$1/P7.out"; printf '%s' "$9" > "$W/$1/P8.out"
  }
  stub good    "$OK1" "$OK2"    "$OK3" "$OK4" "$OK5" "$OK6"  "$OK7"   "$OK8"
  stub unbuilt "$NO1" "$NO2"    "$OK3" "$OK4" "$OK5" "$OK6"  "$OK7"   "$OK8"
  stub early   "$OK1" "$EARLY2" "$OK3" "$OK4" "$OK5" "$OK6"  "$OK7"   "$OK8"
  stub union   "$OK1" "$OK2"    ":lt"  "$OK4" "$OK5" "$OK6"  "$OK7"   "$OK8"
  stub failing "$OK1" "$OK2"    "$OK3" "crashed: error:badarith" "$OK5" "$OK6" "$OK7" "$OK8"
  stub swapped "$OK1" "$OK2"    "$OK3" "$OK4" "2"    "$OK6"  "$OK7"   "$OK8"
  stub arms    "$OK1" "$OK2"    "$OK3" "$OK4" "$OK5" '"ok"' "$OK7"   "$OK8"
  stub matched "$OK1" "$OK2"    "$OK3" "$OK4" "$OK5" "$OK6"  "$CRASH" "$OK8"
  stub kinded  "$OK1" "$OK2"    "$OK3" "$OK4" "$OK5" "$OK6"  "$OK7"   "$CRASH"

  for bad in unbuilt early union failing swapped arms matched kinded; do
    if [ -z "$(judge "$W/$bad")" ]; then
      echo "  x SELF-TEST: '$bad' produced no complaint - the gate cannot see it"; fail=1
    else
      echo "  ok red on $bad"
    fi
  done
  if [ -n "$(judge "$W/good")" ]; then
    echo "  x SELF-TEST: the CORRECT form was rejected -"; judge "$W/good"; fail=1
  else
    echo "  ok green on the correct form"
  fi
  [ "$fail" -eq 0 ] || { echo "self-test FAILED"; exit 1; }
  echo "self-test passed: eight defects seen, correct form accepted"
  exit 0
fi

[ -x "$BSC" ] || { echo "no built bsc at $BSC - run rebar3 escriptize"; exit 2; }
W="$(mktemp -d)"; trap 'rm -rf "$W"' EXIT
probe "$W"
out="$(judge "$W")"
if [ -n "$out" ]; then echo "$out"; exit 1; fi
echo "  ok         an opposite guard pair is credited at its later clause; three-way splits, failing operands, swapped operands and switch arms, list heads written differently and kind-tested orderings are not"
