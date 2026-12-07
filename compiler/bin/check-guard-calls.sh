#!/usr/bin/env bash
#
# A CALL IN A GUARD IS REFUSED IN B#'S VOICE, NEVER IN ERLANG'S.
#
# ENG-256. Probe 63b put a user function call in a guard — `Check(u) when
# IsAdmin(u) == :yes` — and the author was shown the Erlang compiler's own
# report, relayed verbatim under a `compile:` prefix:
#
#     compile: .../guardprobe.bs:21:15: call to local/imported function 'IsAdmin'/1 is illegal in guard
#     %   21| Check(u) when IsAdmin(u) == :yes -> :admin
#
# That text is in no diagnostic term, has no tag, cannot reach `--diagnostics
# term` or `--api` (F16, F17), spells the function as `'IsAdmin'/1`, and leaks
# the Erlang Abstract Format target (ticket 13). The refusal itself is right:
# Erlang admits only its guard BIFs in a guard, and ticket 63 Q4 left that
# inherited. The defect is who says so and how.
#
# WHY SIX REFUSAL PROBES AND NOT ONE. 63d (`wayfinder/prototypes/63d_erlc_leak_sweep/`)
# measured the class: every call form the grammar admits into a guard leaks —
# a local call, the same call in a SWITCH-ARM guard (classified by a different
# walk in `bs_check`, which is how a refusal wired at the clause has missed the
# arm before), a qualified call to a sibling B# module, a foreign call to a
# function that is NOT a guard BIF, a pipe (which lowers to a local call before
# the checker runs), and `ValidateAs<T>(x)`, which leaked the compiler's own
# mangled name `bs@validate@1@r/1`. A gate keyed on 63b's one case would be
# green with five of these still leaking.
#
# WHY TWO CONTROLS. P7 is a foreign call to `:erlang.byte_size`, which IS a
# BEAM guard BIF and compiles today: the plausible-but-wrong fix refuses every
# foreign call in a guard, and P7 is the program that fix breaks. P8 is the
# comparison guard 63b used as its control. Both must compile AND RUN, with
# their value asserted exactly — this repo has shipped a check that asserted
# an absence against a run that never compiled.
#
# F85 (ticket 132): FIVE STANDARD OPERATIONS ARE ADMITTED. `Set.Has`, `Map.Has`,
# `Set.Size`, `Map.Size` and `List.Length` compile to BEAM guard functions and
# may run in a guard. P9-P11 put `Set.Has` in each guard position — a clause, a
# switch arm, a comprehension's `when` — and must compile AND RUN: the check can
# admit the call while the emitter still writes `maps:is_key`, which `erlc`
# refuses in a guard, so only a run proves the pair. P12 is `Map.Get`, held by
# the ticket and the plausible over-admission (`map_get` IS a guard function).
# P13 hands `Set.Has` a list: a guard that is never typed would compile it, and
# `is_map_key` over a list fails the guard quietly instead of refusing. P14
# hands an admitted call a user function, in a comprehension's `when`: the walk
# stops at the call it admits, so without a second look `Big` went unrefused
# and the comprehension compiled and ran. P15 is `Set.Has(s)`: a wrong arity is
# the row's own arity error, not advice to move the call into the body. P16 is
# an undeclared guard BIF inside `Set.Has`, which must read as it does beside
# it — compiled and run — and not as the body's `nothing declares`. P17 looks a
# tuple up in a `set<int>`, in a comprehension's `when`: a body refuses a lookup
# that can never succeed, and a guard that kept only some of the admitted call's
# errors answered 0 instead. P18 hands `Set.Has` a refused call with a fault of
# its own (`Big(n, n)`, and `Big` takes one): the guard's refusal is the one
# error, with no second message about the call it already refuses.

set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BSC="$HERE/_build/default/bin/bsc"

RELAY="compile:"

# ---------------------------------------------------------------------------
# judge — the whole of the gate's opinion, in one place, so --self-test drives
# THIS code path against fixtures rather than a copy of it.
# ---------------------------------------------------------------------------
judge() {
  local dir="$1" p
  # P1-P6: refused, in B#'s voice, with the callee spelled as the author wrote it.
  refused() {
    local n="$1" want="$2" got
    got="$(cat "$dir/P$n.out")"
    case "$got" in
      *"$RELAY"*)
        echo "P$n: the Erlang compiler's report reached the author (got '$got') — a \`$RELAY\` line is the relay in bsc.erl, not a B# diagnostic" ;;
      *"$want"*) ;;
      *) echo "P$n: not refused as '$want' (got '$got')" ;;
    esac
  }
  refused 1 "Check calls IsAdmin in a guard"
  refused 2 "Check calls IsAdmin in a guard"
  refused 3 "Check calls Helper.IsAdmin in a guard"
  refused 4 "Check calls :string.length in a guard"
  refused 5 "Check calls IsAdmin in a guard"
  refused 6 "Check calls ValidateAs in a guard"
  # P7: a foreign GUARD BIF in a guard is legal — inherited from the BEAM, not
  # refused with the rest. EXACT: a diagnostic about this program would name
  # `:long` too.
  p="$(cat "$dir/P7.out")"
  case "$p" in
    ":long") ;;
    *"in a guard"*) echo "P7: a foreign call to a BEAM guard BIF was REFUSED (got '$p') — the fix refused every foreign call, and \`:erlang.byte_size\` is legal in a guard" ;;
    *) echo "P7: the guard-BIF control did not compile and run (got '$p', wanted exactly ':long')" ;;
  esac
  # P8: the comparison control.
  p="$(cat "$dir/P8.out")"
  case "$p" in
    ":admin") ;;
    *) echo "P8: the comparison control did not compile and run (got '$p', wanted exactly ':admin') — the probes above measured nothing" ;;
  esac
  # P9-P11: an admitted standard operation compiles and runs in each position.
  admitted() {
    local n="$1" want="$2" where="$3"
    p="$(cat "$dir/P$n.out")"
    case "$p" in
      "$want") ;;
      *"in a guard"*) echo "P$n: Set.Has in $where was REFUSED (got '$p') — ticket 132 admits it" ;;
      *"$RELAY"*) echo "P$n: Set.Has in $where reached erlc as an illegal guard (got '$p') — the emitter must write is_map_key, not maps:is_key" ;;
      *) echo "P$n: Set.Has in $where did not compile and run (got '$p', wanted exactly '$want')" ;;
    esac
  }
  admitted 9 ":three" "a clause guard"
  admitted 10 ":stocked" "a switch-arm guard"
  admitted 11 "2" "a comprehension's when"
  # P12: Map.Get stays refused — the held operation.
  refused 12 "Check calls Map.Get in a guard"
  # P13: an admitted call's argument is typed in the guard.
  refused 13 "Check hands Set.Has an argument it does not accept"
  # P14: an admitted call does not admit what it is handed.
  refused 14 "Count calls Big in a guard"
  # P15: a wrong arity is the row's arity error.
  refused 15 "In calls Set.Has/1, and \`Set.Has\` takes 2 arguments"
  # P16: a guard BIF inside an admitted call compiles and runs.
  p="$(cat "$dir/P16.out")"
  case "$p" in
    ":three") ;;
    *) echo "P16: a guard BIF inside Set.Has did not compile and run (got '$p', wanted exactly ':three') — beside Set.Has it does" ;;
  esac
  # P17: a lookup that can never succeed is refused in a guard as in a body.
  refused 17 "Count has Set.Has look for (int, int) in a collection whose keys are int"
  # P18: a refused call inside an admitted one is reported once.
  refused 18 "In calls Big in a guard"
  case "$(grep -c 'error:' "$dir/P18.out")" in
    1) ;;
    *) echo "P18: a refused call inside Set.Has was reported more than once (got '$(cat "$dir/P18.out")')" ;;
  esac
}

probe() {
  local dir="$1"
  mkdir -p "$dir/P1" "$dir/P2" "$dir/P3/Helper" "$dir/P4" "$dir/P5" "$dir/P6" "$dir/P7" "$dir/P8" \
           "$dir/P9" "$dir/P10" "$dir/P11" "$dir/P12" "$dir/P13" "$dir/P14" "$dir/P15" "$dir/P16" "$dir/P17" "$dir/P18"
  # P1 — a local call in a clause guard (63b).
  printf 'module P1\n\npublic atom IsAdmin(int u)\nIsAdmin(1) -> :yes\nIsAdmin(_) -> :no\n\npublic atom Check(int u)\nCheck(u) when IsAdmin(u) == :yes -> :admin\nCheck(_) -> :ordinary\n' > "$dir/P1/p1.bs"
  # P2 — the same call in a switch-arm guard.
  printf 'module P2\n\npublic atom IsAdmin(int u)\nIsAdmin(1) -> :yes\nIsAdmin(_) -> :no\n\npublic atom Check(int u)\nCheck(u) -> u switch {\n    n when IsAdmin(n) == :yes => :admin,\n    _ => :ordinary\n}\n' > "$dir/P2/p2.bs"
  # P3 — a qualified call to a sibling module.
  printf 'module P3.Helper\n\npublic atom IsAdmin(int u)\nIsAdmin(1) -> :yes\nIsAdmin(_) -> :no\n' > "$dir/P3/Helper/helper.bs"
  printf 'module P3\n\npublic atom Check(int u)\nCheck(u) when Helper.IsAdmin(u) == :yes -> :admin\nCheck(_) -> :ordinary\n' > "$dir/P3/p3.bs"
  # P4 — a foreign call to a function that is NOT a guard BIF.
  printf 'module P4\n\nusing :string {\n    int length(binary s)\n}\n\npublic atom Check(binary s)\nCheck(s) when :string.length(s) > 2 -> :long\nCheck(_) -> :short\n' > "$dir/P4/p4.bs"
  # P5 — a pipe, which lowers to a local call before the checker.
  printf 'module P5\n\npublic atom IsAdmin(int u)\nIsAdmin(1) -> :yes\nIsAdmin(_) -> :no\n\npublic atom Check(int u)\nCheck(u) when (u |> IsAdmin()) == :yes -> :admin\nCheck(_) -> :ordinary\n' > "$dir/P5/p5.bs"
  # P6 — the instantiation bracket, which leaked a mangled internal name.
  printf 'module P6\n\npublic atom Check(term t)\nCheck(t) when ValidateAs<int>(t) == (:ok, 1) -> :one\nCheck(_) -> :other\n' > "$dir/P6/p6.bs"
  # P7 — CONTROL: a foreign call to a BEAM guard BIF. Compiles and runs.
  printf 'module P7\n\nusing :erlang {\n    int byte_size(binary b)\n}\n\npublic atom Check(binary b)\nCheck(b) when :erlang.byte_size(b) > 2 -> :long\nCheck(_) -> :short\n' > "$dir/P7/p7.bs"
  # P8 — CONTROL: the comparison guard. Compiles and runs.
  printf 'module P8\n\npublic atom Check(int u)\nCheck(u) when u == 1 -> :admin\nCheck(_) -> :ordinary\n' > "$dir/P8/p8.bs"
  # P9 — ADMITTED: Set.Has in a clause guard. Compiles and runs.
  printf 'module P9\n\npublic atom Check(list<int> xs)\nCheck(xs) -> In(Set.FromList(xs))\n\nprivate atom In(set<int> s)\nIn(s) when Set.Has(s, 3) -> :three\nIn(_) -> :none\n' > "$dir/P9/p9.bs"
  # P10 — ADMITTED: Set.Has in a switch-arm guard. Compiles and runs.
  printf 'module P10\n\npublic atom Check(list<int> xs)\nCheck(xs) -> Pick(Set.FromList(xs), 3)\n\nprivate atom Pick(set<int> s, int n)\nPick(s, n) -> n switch {\n    i when Set.Has(s, i) => :stocked,\n    _ => :missing\n}\n' > "$dir/P10/p10.bs"
  # P11 — ADMITTED: Set.Has in a comprehension when. Compiles and runs.
  printf 'module P11\n\npublic int Check(list<int> xs)\nCheck(xs) -> Count(Set.FromList(xs), xs)\n\nprivate int Count(set<int> s, list<int> xs)\nCount(s, xs) -> List.Length([x for x in xs when Set.Has(s, x + 1)])\n' > "$dir/P11/p11.bs"
  # P12 — HELD: Map.Get in a guard is refused.
  printf 'module P12\n\npublic atom Check(map<string, int> m)\nCheck(m) when Map.Get(m, "tea") == 1 -> :cheap\nCheck(_) -> :dear\n' > "$dir/P12/p12.bs"
  # P13 — TYPED: Set.Has handed a list is refused.
  printf 'module P13\n\npublic atom Check(list<int> xs)\nCheck(xs) when Set.Has(xs, 1) -> :seen\nCheck(_) -> :unseen\n' > "$dir/P13/p13.bs"
  # P14 — NESTED: a user call inside an admitted one, in a comprehension when.
  printf 'module P14\n\npublic int Check(list<int> xs)\nCheck(xs) -> Count(Set.FromList(xs), xs)\n\nprivate int Count(set<int> s, list<int> xs)\nCount(s, xs) -> List.Length([x for x in xs when Set.Has(s, Big(x))])\n\nprivate int Big(int n)\nBig(n) -> n * 10\n' > "$dir/P14/p14.bs"
  # P15 — ARITY: Set.Has with one argument.
  printf 'module P15\n\npublic atom Check(list<int> xs)\nCheck(xs) -> In(Set.FromList(xs))\n\nprivate atom In(set<int> s)\nIn(s) when Set.Has(s) -> :three\nIn(_) -> :none\n' > "$dir/P15/p15.bs"
  # P16 — BIF: an undeclared guard BIF inside Set.Has. Compiles and runs.
  printf 'module P16\n\npublic atom Check(list<int> xs)\nCheck(xs) -> In(Set.FromList(xs), -3)\n\nprivate atom In(set<int> s, int n)\nIn(s, n) when Set.Has(s, :erlang.abs(n)) -> :three\nIn(_, _) -> :none\n' > "$dir/P16/p16.bs"
  # P17 — NEVER FOUND: a tuple sought in a set<int>, in a comprehension when.
  printf 'module P17\n\npublic int Check(list<int> xs)\nCheck(xs) -> Count(Set.FromList(xs), xs)\n\nprivate int Count(set<int> s, list<int> xs)\nCount(s, xs) -> List.Length([x for x in xs when Set.Has(s, (x, x))])\n' > "$dir/P17/p17.bs"
  # P18 — ONCE: a refused call with a wrong arity inside Set.Has.
  printf 'module P18\n\npublic atom Check(list<int> xs)\nCheck(xs) -> In(Set.FromList(xs), 3)\n\nprivate atom In(set<int> s, int n)\nIn(s, n) when Set.Has(s, Big(n, n)) -> :three\nIn(_, _) -> :none\n\nprivate int Big(int n)\nBig(n) -> n * 10\n' > "$dir/P18/p18.bs"
  local n
  for n in 1 2 3 4 5 6 12 13 15 18; do
    "$BSC" --src-root "$dir" "$dir/P$n" > "$dir/P$n.out" 2>&1 || true
  done
  "$BSC" --src-root "$dir" "$dir/P7" Check '"abcd"' > "$dir/P7.out" 2>&1 || true
  "$BSC" --src-root "$dir" "$dir/P8" Check 1 > "$dir/P8.out" 2>&1 || true
  "$BSC" --src-root "$dir" "$dir/P9" Check '[1, 2, 3]' > "$dir/P9.out" 2>&1 || true
  "$BSC" --src-root "$dir" "$dir/P10" Check '[1, 2, 3]' > "$dir/P10.out" 2>&1 || true
  "$BSC" --src-root "$dir" "$dir/P11" Check '[1, 2, 3, 7]' > "$dir/P11.out" 2>&1 || true
  "$BSC" --src-root "$dir" "$dir/P14" Check '[1, 2, 3]' > "$dir/P14.out" 2>&1 || true
  "$BSC" --src-root "$dir" "$dir/P16" Check '[1, 2, 3]' > "$dir/P16.out" 2>&1 || true
  "$BSC" --src-root "$dir" "$dir/P17" Check '[1, 2, 3]' > "$dir/P17.out" 2>&1 || true
}

# ---------------------------------------------------------------------------
# --self-test — sixteen defects and one correct form. A check that fires on
# everything passes the red half and is worthless, so the green half is not
# optional.
#
#   leak         the text before F41: the Erlang compiler's report, relayed
#   silent       nothing refuses — the six probes compile
#   wrong        refused, but as a different B# diagnostic
#   half         the clause is refused and the switch arm still leaks — the
#                defect a refusal wired only in the clause walk produces
#   bif_refused  every foreign call refused, including the guard BIF (P7)
#   cry_wolf     the comparison control is refused too
#   std_refused  the text before F85: Set.Has refused in every position
#   is_key_leak  the check admits Set.Has but the emitter writes maps:is_key,
#                so erlc's report reaches the author
#   arm_missed   admitted in a clause and a comprehension, refused in the arm
#   get_admitted Map.Get admitted along with the five, so it runs
#   untyped      Set.Has over a list compiles, and the guard quietly fails
#   nested       an admitted call's arguments go unwalked: P14 compiles and runs
#   arity_moved  a wrong arity is told to move the call into the body (P15)
#   bif_split    a guard BIF is refused inside Set.Has, accepted beside it (P16)
#   never_found  a lookup that can never succeed compiles and answers 0 (P17)
#   twice        a refused call inside Set.Has also gets its own arity error (P18)
# ---------------------------------------------------------------------------
if [ "${1:-}" = "--self-test" ]; then
  W="$(mktemp -d)"; trap 'rm -rf "$W"' EXIT
  fail=0
  BODY="  a guard asks a question about the values a clause already
  matched; it cannot call a function. Move the call into the
  body and switch on its answer."
  LOCAL="p1.bs:8:15: error: Check calls IsAdmin in a guard
$BODY"
  ARM="p2.bs:9:12: error: Check calls IsAdmin in a guard
$BODY"
  QUAL="p3.bs:4:21: error: Check calls Helper.IsAdmin in a guard
$BODY"
  FOREIGN="p4.bs:8:15: error: Check calls :string.length in a guard
  only the BEAM's own guard functions may run in a guard, and
  \`:string.length\` is not one of them. Move the call into the
  body and switch on its answer."
  PIPE="p5.bs:8:18: error: Check calls IsAdmin in a guard
$BODY"
  INST="p6.bs:4:15: error: Check calls ValidateAs in a guard
$BODY"
  RAW1="compile: p1.bs:8:15: call to local/imported function 'IsAdmin'/1 is illegal in guard
%    8| Check(u) when IsAdmin(u) == :yes -> :admin
%     |               ^"
  RAW2="compile: p2.bs:9:12: call to local/imported function 'IsAdmin'/1 is illegal in guard"
  RAW3="compile: p3.bs:4:21: illegal guard expression"
  RAW4="compile: p4.bs:8:15: illegal guard expression"
  RAW5="compile: p5.bs:8:18: call to local/imported function 'IsAdmin'/1 is illegal in guard"
  RAW6="compile: p6.bs:4:15: call to local/imported function bs@validate@1@r/1 is illegal in guard"
  SWITCH="p1.bs:8:15: error: Check has a switch in a guard"
  BIFNO="p7.bs:8:15: error: Check calls :erlang.byte_size in a guard"
  CTLNO="p8.bs:4:15: error: Check calls u in a guard"
  GET="p12.bs:4:18: error: Check calls Map.Get in a guard
$BODY"
  ARG="p13.bs:4:19: error: Check hands Set.Has an argument it does not accept
  argument 1 is not covered by Set.Has's declared type:
    list<int>
  the clause to add here:
    Check([]) -> ...
    Check([n, ..]) -> ..."
  NEST="p14.bs:7:60: error: Count calls Big in a guard
$BODY"
  ARITY="p15.bs:7:15: error: In calls Set.Has/1, and \`Set.Has\` takes 2 arguments
  the operations under a reserved qualifier are the compiler's own,
  so the arity is fixed rather than overloadable."
  MOVED="p15.bs:7:15: error: In calls Set.Has in a guard
$BODY"
  UNDECL="p16.bs:7:26: error: In calls :erlang.abs/1, which nothing declares
  every function has a signature. Write one, or fix the name."
  NEVER="p17.bs:7:52: error: Count has Set.Has look for (int, int) in a collection whose keys are int
  argument 2 can never equal one of them, so the answer is fixed
  before the program runs."
  ONCE="p18.bs:7:26: error: In calls Big in a guard
$BODY"
  TWICE="p18.bs:7:26: error: In calls Big with 2 arguments, and it takes 1
$ONCE"
  STD9="p9.bs:7:15: error: In calls Set.Has in a guard
$BODY"
  STD10="p10.bs:8:15: error: Pick calls Set.Has in a guard
$BODY"
  STD11="p11.bs:7:52: error: Count calls Set.Has in a guard
$BODY"
  LEAK9="compile: p9.bs:7:15: illegal guard expression"
  LEAK10="compile: p10.bs:8:15: illegal guard expression"
  stub() {
    mkdir -p "$W/$1"
    printf '%s' "$2" > "$W/$1/P1.out"; printf '%s' "$3" > "$W/$1/P2.out"
    printf '%s' "$4" > "$W/$1/P3.out"; printf '%s' "$5" > "$W/$1/P4.out"
    printf '%s' "$6" > "$W/$1/P5.out"; printf '%s' "$7" > "$W/$1/P6.out"
    printf '%s' "$8" > "$W/$1/P7.out"; printf '%s' "$9" > "$W/$1/P8.out"
    printf '%s' "${10}" > "$W/$1/P9.out"; printf '%s' "${11}" > "$W/$1/P10.out"
    printf '%s' "${12}" > "$W/$1/P11.out"; printf '%s' "${13}" > "$W/$1/P12.out"
    printf '%s' "${14}" > "$W/$1/P13.out"; printf '%s' "${15}" > "$W/$1/P14.out"
    printf '%s' "${16}" > "$W/$1/P15.out"; printf '%s' "${17}" > "$W/$1/P16.out"
    printf '%s' "${18}" > "$W/$1/P17.out"; printf '%s' "${19}" > "$W/$1/P18.out"
  }
  F85_GOOD=(":three" ":stocked" "2" "$GET" "$ARG" "$NEST")
  stub good        "$LOCAL" "$ARM"  "$QUAL" "$FOREIGN" "$PIPE" "$INST" ":long" ":admin" "${F85_GOOD[@]}" "$ARITY" ":three" "$NEVER" "$ONCE"
  stub leak        "$RAW1"  "$RAW2" "$RAW3" "$RAW4"    "$RAW5" "$RAW6" ":long" ":admin" "${F85_GOOD[@]}" "$ARITY" ":three" "$NEVER" "$ONCE"
  stub silent      ":admin" ":admin" ":admin" ":long"  ":admin" ":one" ":long" ":admin" "${F85_GOOD[@]}" "$ARITY" ":three" "$NEVER" "$ONCE"
  stub wrong       "$SWITCH" "$SWITCH" "$SWITCH" "$SWITCH" "$SWITCH" "$SWITCH" ":long" ":admin" "${F85_GOOD[@]}" "$ARITY" ":three" "$NEVER" "$ONCE"
  stub half        "$LOCAL" "$RAW2" "$QUAL" "$FOREIGN" "$PIPE" "$INST" ":long" ":admin" "${F85_GOOD[@]}" "$ARITY" ":three" "$NEVER" "$ONCE"
  stub bif_refused "$LOCAL" "$ARM"  "$QUAL" "$FOREIGN" "$PIPE" "$INST" "$BIFNO" ":admin" "${F85_GOOD[@]}" "$ARITY" ":three" "$NEVER" "$ONCE"
  stub cry_wolf    "$LOCAL" "$ARM"  "$QUAL" "$FOREIGN" "$PIPE" "$INST" ":long" "$CTLNO" "${F85_GOOD[@]}" "$ARITY" ":three" "$NEVER" "$ONCE"
  stub std_refused "$LOCAL" "$ARM"  "$QUAL" "$FOREIGN" "$PIPE" "$INST" ":long" ":admin" "$STD9" "$STD10" "$STD11" "$GET" "$ARG" "$NEST" "$ARITY" ":three" "$NEVER" "$ONCE"
  stub is_key_leak "$LOCAL" "$ARM"  "$QUAL" "$FOREIGN" "$PIPE" "$INST" ":long" ":admin" "$LEAK9" "$LEAK10" "2" "$GET" "$ARG" "$NEST" "$ARITY" ":three" "$NEVER" "$ONCE"
  stub arm_missed  "$LOCAL" "$ARM"  "$QUAL" "$FOREIGN" "$PIPE" "$INST" ":long" ":admin" ":three" "$STD10" "2" "$GET" "$ARG" "$NEST" "$ARITY" ":three" "$NEVER" "$ONCE"
  stub get_admitted "$LOCAL" "$ARM" "$QUAL" "$FOREIGN" "$PIPE" "$INST" ":long" ":admin" ":three" ":stocked" "2" "" "$ARG" "$NEST" "$ARITY" ":three" "$NEVER" "$ONCE"
  stub untyped     "$LOCAL" "$ARM"  "$QUAL" "$FOREIGN" "$PIPE" "$INST" ":long" ":admin" ":three" ":stocked" "2" "$GET" "" "$NEST" "$ARITY" ":three" "$NEVER" "$ONCE"
  stub arity_moved "$LOCAL" "$ARM"  "$QUAL" "$FOREIGN" "$PIPE" "$INST" ":long" ":admin" ":three" ":stocked" "2" "$GET" "$ARG" "$NEST" "$MOVED" ":three" "$NEVER" "$ONCE"
  stub bif_split   "$LOCAL" "$ARM"  "$QUAL" "$FOREIGN" "$PIPE" "$INST" ":long" ":admin" ":three" ":stocked" "2" "$GET" "$ARG" "$NEST" "$ARITY" "$UNDECL" "$NEVER" "$ONCE"
  stub never_found "$LOCAL" "$ARM"  "$QUAL" "$FOREIGN" "$PIPE" "$INST" ":long" ":admin" ":three" ":stocked" "2" "$GET" "$ARG" "$NEST" "$ARITY" ":three" "0" "$ONCE"
  stub twice       "$LOCAL" "$ARM"  "$QUAL" "$FOREIGN" "$PIPE" "$INST" ":long" ":admin" ":three" ":stocked" "2" "$GET" "$ARG" "$NEST" "$ARITY" ":three" "$NEVER" "$TWICE"
  stub nested      "$LOCAL" "$ARM"  "$QUAL" "$FOREIGN" "$PIPE" "$INST" ":long" ":admin" ":three" ":stocked" "2" "$GET" "$ARG" "0" "$ARITY" ":three" "$NEVER" "$ONCE"

  for bad in leak silent wrong half bif_refused cry_wolf std_refused is_key_leak arm_missed get_admitted untyped nested arity_moved bif_split never_found twice; do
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
  echo "self-test passed: sixteen defects seen, correct form accepted"
  exit 0
fi

[ -x "$BSC" ] || { echo "no built bsc at $BSC - run rebar3 escriptize"; exit 2; }
W="$(mktemp -d)"; trap 'rm -rf "$W"' EXIT
probe "$W"
out="$(judge "$W")"
if [ -n "$out" ]; then echo "$out"; exit 1; fi
echo "  ok         every call form in a guard is refused in B#'s voice; a guard BIF, a comparison and the five admitted standard operations run"
