#!/usr/bin/env bash
#
# F86 / ENG-1159 — A TEST IS A DECLARATION, AND `assert` IS ITS ONE ASSERTION.
#
# Ticket 133. One module of six tests is compiled by `bsc` and each test is
# called as EUnit calls it. What each raised is printed on one line, as the
# EUnit term's kind and its parts, and compared whole: a failure that printed
# the right kind with an empty expression is still the defect this guards.
#
#   P1  `assert Halve(8) == 4` passes.
#   P2  `assert Halve(8) == 5` is `assertEqual`, with the B# source of the left,
#       `5` as expected and `4` as the value. Red under `swapped`, which puts
#       the two sides the other way round, and under `no_text`.
#   P3  `assert Halve(8) > 10` is `assert`, expected `true`, value `false`. Red
#       under `no_text`.
#   P4  `assert Halve(3) raises (:odd, _)` passes.
#   P5  `assert Halve(4) raises (:odd, _)` is `assertException` with the value
#       it returned. Red under `no_text`.
#   P6  `assert Halve(3) raises (:odd, 5)` is `assertException` naming the
#       raise it did not match. Red under `catch_all`, which passes on any raise.
#   P7  an `assert` in a function that is not a test is refused. Red under
#       `anywhere`, which compiles it.
#   P8  EUnit, handed the module, finds the six and counts them: two pass
#       and the four written to fail fail. Red under
#       `unexported`, which emits a test and leaves it out of the exports.

set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BSC="$HERE/_build/default/bin/bsc"

CASES="P1 P2 P3 P4 P5 P6 P7 P8"

expected_value() {
  case "$1" in
    P1) echo 'pass' ;;
    P2) echo 'assertEqual expression="Halve(8)" expected=5 value=4' ;;
    P3) echo 'assert expression="Halve(8) > 10" expected=true value=false' ;;
    P4) echo 'pass' ;;
    P5) echo 'assertException expression="Halve(4)" pattern="(:odd, _)" unexpected_success=2' ;;
    P6) echo 'assertException expression="Halve(3)" pattern="(:odd, 5)" unexpected_exception=error:{odd,3}' ;;
    P7) echo 'error: Checked asserts, and only a test may' ;;
    P8) echo 'Failed: 4.  Skipped: 0.  Passed: 2.' ;;
  esac
}

# ---------------------------------------------------------------------------
# judge — the gate's whole opinion, driven by --self-test against fixtures.
# ---------------------------------------------------------------------------
judge() {
  local dir="$1" v out want
  for v in $CASES; do
    out="$(cat "$dir/$v.out")"
    want="$(expected_value "$v")"
    [ "$out" = "$want" ] || echo "$v: wanted '$want', got '$out'"
  done
}

# ---------------------------------------------------------------------------
# probe — compile the two modules, then call each test as EUnit would.
# ---------------------------------------------------------------------------
probe() {
  local dir="$1"
  mkdir -p "$dir/Halves" "$dir/Outside" "$dir/ebin"
  { printf 'module Halves\n\n'
    printf 'public int Halve(int n)\n'
    printf 'Halve(n) when n %% 2 == 0 -> n / 2\n'
    printf 'Halve(n)                 -> raise (:odd, n)\n\n'
    printf 'test "P1" ->\n    assert Halve(8) == 4\n\n'
    printf 'test "P2" ->\n    assert Halve(8) == 5\n\n'
    printf 'test "P3" ->\n    assert Halve(8) > 10\n\n'
    printf 'test "P4" ->\n    assert Halve(3) raises (:odd, _)\n\n'
    printf 'test "P5" ->\n    assert Halve(4) raises (:odd, _)\n\n'
    printf 'test "P6" ->\n    assert Halve(3) raises (:odd, 5)\n'
  } > "$dir/Halves/halves.bs"
  { printf 'module Outside\n\n'
    printf 'public int Checked(int n)\n'
    printf 'Checked(n) -> assert n > 0\n'
  } > "$dir/Outside/outside.bs"
  "$BSC" -o "$dir/ebin" --src-root "$dir" "$dir/Halves" > "$dir/compile.out" 2>&1 || true
  "$BSC" -o "$dir/ebin" --src-root "$dir" "$dir/Outside" 2>&1 \
    | grep -o 'error: .*' | head -n 1 > "$dir/P7.out" || true
  erl -noshell -pa "$dir/ebin" -eval '
    [Dir] = init:get_plain_arguments(),
    Show = fun(V) -> lists:flatten(io_lib:format("~0p", [V])) end,
    Part = fun(K, I) ->
               case lists:keyfind(K, 1, I) of
                 {K, {error, R, _}} -> " " ++ atom_to_list(K) ++ "=error:" ++ Show(R);
                 {K, V} when K =:= expression; K =:= pattern ->
                     " " ++ atom_to_list(K) ++ "=\"" ++ V ++ "\"";
                 {K, V} -> " " ++ atom_to_list(K) ++ "=" ++ Show(V);
                 false -> ""
               end
           end,
    Run = fun(T) ->
            Line = try '"'"'Halves'"'"':(list_to_atom(T ++ "_test"))() of
                     _ -> "pass"
                   catch
                     error:{Kind, I} when is_list(I) ->
                       atom_to_list(Kind) ++ lists:append([Part(K, I) || K <- [expression, pattern, expected, value, unexpected_success, unexpected_exception]]);
                     error:undef -> "unreachable";
                     C:R -> "crashed " ++ Show({C, R})
                   end,
            file:write_file(filename:join(Dir, T ++ ".out"), Line)
          end,
    [Run(T) || T <- ["P1", "P2", "P3", "P4", "P5", "P6"]],
    halt().' -extra "$dir" > /dev/null 2>&1 || true
  erl -noshell -pa "$dir/ebin" -eval 'eunit:test('"'"'Halves'"'"'), halt().' 2>&1 \
    | grep -o 'Failed: .*\|There were no tests to run\.\|All .* passed\.' | head -n 1 > "$dir/P8.out" || true
}

# ---------------------------------------------------------------------------
# --self-test — six defects and one correct form.
#
#   untested    the compiler before F86: nothing parses, every case is red
#   no_text     the EUnit term is right and its expression is empty
#   swapped     `assertEqual`'s expected and value change places
#   catch_all   `raises` passes on any raise, whatever its pattern
#   anywhere    `assert` compiles outside a test
#   unexported  a test is emitted and left out of the exports
#
# Each is required to be red on exactly the cases it breaks and green on the
# rest. `swapped`, `anywhere` and `unexported` break one case; `catch_all`
# breaks P6 and, with it, the EUnit count P8; `no_text` breaks every case
# that prints an expression; `untested` breaks all eight.
# ---------------------------------------------------------------------------
if [ "${1:-}" = "--self-test" ]; then
  W="$(mktemp -d)"; trap 'rm -rf "$W"' EXIT
  fail=0

  stub() { # name, then an output per case, in the order of CASES
    local d="$W/$1"; shift
    mkdir -p "$d"
    local i=1 v
    for v in $CASES; do
      eval "printf '%s' \"\${$i}\"" > "$d/$v.out"
      i=$((i + 1))
    done
  }
  for v in $CASES; do eval "G_$v=\"\$(expected_value $v)\""; done
  PARSE='error: syntax error before: '"'"'test'"'"''

  stub good       "$G_P1" "$G_P2" "$G_P3" "$G_P4" "$G_P5" "$G_P6" "$G_P7" "$G_P8"
  stub untested   unreachable unreachable unreachable unreachable unreachable unreachable \
                  "$PARSE" ''
  stub no_text    "$G_P1" 'assertEqual expression="" expected=5 value=4' \
                  'assert expression="" expected=true value=false' "$G_P4" \
                  'assertException expression="" pattern="" unexpected_success=2' \
                  'assertException expression="" pattern="" unexpected_exception=error:{odd,3}' \
                  "$G_P7" "$G_P8"
  stub swapped    "$G_P1" 'assertEqual expression="Halve(8)" expected=4 value=5' \
                  "$G_P3" "$G_P4" "$G_P5" "$G_P6" "$G_P7" "$G_P8"
  stub catch_all  "$G_P1" "$G_P2" "$G_P3" "$G_P4" "$G_P5" pass "$G_P7" 'Failed: 3.  Skipped: 0.  Passed: 3.'
  stub anywhere   "$G_P1" "$G_P2" "$G_P3" "$G_P4" "$G_P5" "$G_P6" '' "$G_P8"
  stub unexported "$G_P1" "$G_P2" "$G_P3" "$G_P4" "$G_P5" "$G_P6" "$G_P7" 'There were no tests to run.'

  only() { # stub, the cases it must be red on
    if [ "$(judge "$W/$1" | cut -d: -f1 | tr '\n' ' ')" = "$2 " ]; then
      echo "  ok red on $1, at $2"
    else
      echo "  FAIL $1: wanted red at $2, judge said: $(judge "$W/$1" | cut -d: -f1 | tr '\n' ' ')"
      fail=1
    fi
  }
  if [ -n "$(judge "$W/good")" ]; then
    echo "  FAIL the correct form is red:"; judge "$W/good"; fail=1
  else
    echo "  ok green on the correct form"
  fi
  only untested   "P1 P2 P3 P4 P5 P6 P7 P8"
  only no_text    "P2 P3 P5 P6"
  only swapped    "P2"
  only catch_all  "P6 P8"
  only anywhere   "P7"
  only unexported "P8"
  exit "$fail"
fi

W="$(mktemp -d)"; trap 'rm -rf "$W"' EXIT
probe "$W"
if [ -n "$(judge "$W")" ]; then
  echo "check-test-declarations: FAILED"
  judge "$W"
  echo "--- bsc on Halves:"; cat "$W/compile.out"
  exit 1
fi
echo "check-test-declarations: ok, $(wc -w <<<"$CASES" | tr -d ' ') cases"
