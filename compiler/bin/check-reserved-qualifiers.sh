#!/usr/bin/env bash
#
# `List` IS AN OPERATION SET THE COMPILER KNOWS, NOT A MODULE IT SHIPS.
#
# Ticket 67 chose (b) over (a), and the two are indistinguishable from anything a
# program PRINTS. `List.Sum([2,2,2])` is `6` whether the operation lowered at the
# site or resolved through the module table to a shipped `List.beam`. That is the
# whole reason this gate exists and the whole reason P2 reads the compiled
# artefact's import chunk instead of its output: the eunit suite asserts the
# values, and a value cannot tell the two designs apart.
#
# TICKET 96 Q1 MOVED WHERE THE OPERATION LOWERS, NOT WHAT IS REFUSED. A standard
# operation is a row over the OTP function that already does it: `List.Sum` is
# `lists:sum/1`. So P2 now wants `lists` in the import chunk and still refuses
# any capitalised module there — `List`, `Map`, or a qualifier added later, each
# a module B# would have to ship, and none does. F32 read 67 as forbidding the stdlib call;
# 67 never weighed one, and that reading is what 96 Q1 overturned.
#
# THE OVER-INFORMED STUB IS THE POINT OF THE SELF-TEST. `shipped_module` below
# gets P1 right — it prints `6` — and is 67's (a). A gate that only checked the
# value would pass it, ship the wrong design, and report success. It is the one
# stub that has to be constructed rather than merely broken.
#
# THREE RULES THAT FAIL IN OPPOSITE DIRECTIONS, hence three pairs of probes.
# Every refusal here has a neighbouring program that must still be ACCEPTED, and
# a check missing that half passes the red probe while being wrong:
#
#   P3 `module List` is refused        · P4 `module Shop.List` is NOT — 67 Q6
#                                          declined burning the path segment, so
#                                          a check on the dotted path takes the
#                                          option the ticket refused
#   P5 `using Shop` + `List.Sum(…)`    · P6 `using Shop` + `Ints.Sum(…)` is NOT —
#      is refused                          the namespace tier still works; it is
#                                          one word that cannot be its short name
#   P7 an operation the table lacks    · and it must NOT be reported as a missing
#      is refused                          import: "add `using List`" is advice
#                                          that can never work
#
# P8 IS P2 FOR `Map`, which held no operation until F75. Its rows lower to
# `maps`, so the beam of a program calling them must call `maps` and no
# capitalised module. P2 alone cannot see a `Map` row that generated a local
# walker: the probe there calls only `List`.
#
# P9 TO P12 ARE THE PAIR (ticket 108, F81). An operation that can find nothing
# comes twice: `Map.Get` crashes on a missing key and `Map.?Get`, marked with a
# `?` after the qualifier's dot, answers `:nothing`. The four probes fail in
# four directions, and two of them are the wrong design returning a value:
#
#   P9  the marked form answers        · a marker that parsed and lowered to the
#       `(7, :nothing)`                   plain form crashes instead
#   P10 the plain form crashes on a    · a plain form that answers `:nothing` is
#       missing key                       the non-preferred half shipped alone,
#                                         the silent-absent read 48 Q8 refused
#   P11 `Ints.?Sum(…)` on a user's     · P6 is its control: the same call with
#       module is refused                 no marker must still give 6
#   P12 `List.?Sum(…)` is refused      · and not as "no operation `?Sum`", a
#       naming `List.Sum`                 name nobody can go and find
#
# P13 TO P15 ARE `List`'S PAIRS (F88): `List.First` and `List.Last` crash on an
# empty list, and `List.?First` and `List.?Last` answer `:nothing`. P13 reads
# both marked forms over `[3, 5, 7]` and over `[]` in one program, so a `?Last`
# lowered as `?First` answers `3` where `7` is wanted; P14 and P15 run each
# plain form over `[]`, where an answer instead of a crash is the silent-absent
# read 48 Q8 refused.
#
# P16 TO P18 ARE `Enum`'S PAIRS (F89, under `Enum` by ticket 138). P16 reads
# four marked forms over `[3, 7, 5]` and one over `[]` in one program: the
# largest element is in the middle, `?MinBy` takes a negated key so an element
# compared in place of its key answers `3`, `?Find` has two matches, and
# `?At(xs, -1)` counts from the end. P17 runs `Enum.Max` over `[]`, which must
# crash. P18 writes `List.Max`, which must be refused as an operation `List`
# lacks: the six live under `Enum`, as `SortBy` does.
#
# A QUALIFIER ADDED AFTER `List` AND `Map` IS JUDGED BY ONE FUNCTION, `judge_qualifier`.
# Ticket 96 Q6 gave every qualifier the standard environment adds its name on the
# terms `List` took it, so the opinions are the same five for each and only the
# programs differ: the row answers, the beam calls the OTP function the row names
# and no capitalised module, `module <Q>` is refused, `module Shop.Text.<Q>` is
# not, and a namespace import that short-qualifies a module to `<Q>` is refused at
# the call with the full path printed. `String` is the first (F76) and `Int` the
# second (F77), which adds one output of its own: what a failed conversion
# raises. `Enum` is the third (F78), and its one more is what an argument of two
# kinds is told, and what one operation answers over a map and then a list (F82). `File` is the fourth (F79), and its one output more is what a file that
# cannot be read raises (ticket 127 Q2). `Set` is the fifth (F83), and its one more
# is what a set is called in a diagnostic (ticket 128). `Heap` is the sixth (F90),
# and its two more are what a heap is called in a diagnostic and what `Heap.Pop`
# of an empty heap does (tickets 142 and 143). The probe reads the beam's imports as
# `module:function/arity`, because `erlang` is in every beam and a row over a BIF
# would pass a check on the module alone.
#
# TICKET 127 Q1 ASKED FOR `File` WHAT TICKET 67 ASKED FOR `List`, and answered
# the same: no `File` written in B# ships. `f_shipped` in the self-test is that
# other answer, with the right bytes and the right crash.
#
# P7's second half is a real regression risk rather than a hypothetical. Measured
# on 2026-09-04, before this feature: `List.Frobnicate([n])` was refused with
# "List is called but never imported", hinting "add `using List`". Falling back to
# that path for an unknown operation would look like a working refusal and send
# every author somewhere that cannot compile.

set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BSC="$HERE/_build/default/bin/bsc"

# ---------------------------------------------------------------------------
# judge — the whole of the gate's opinion, in one place, so that --self-test
# drives THIS code path against fixtures rather than a second copy of it.
# ---------------------------------------------------------------------------
judge() {
  local dir="$1" p1 p2 p3 p4 p5 p6 p7 p8 p9 p10 p11 p12 p13 p14 p15 p16 p17 p18
  p1="$(cat "$dir/P1.out")"; p2="$(cat "$dir/P2.out")"
  p3="$(cat "$dir/P3.out")"; p4="$(cat "$dir/P4.out")"
  p5="$(cat "$dir/P5.out")"; p6="$(cat "$dir/P6.out")"
  p7="$(cat "$dir/P7.out")"; p8="$(cat "$dir/P8.out")"
  p9="$(cat "$dir/P9.out")"; p10="$(cat "$dir/P10.out")"
  p11="$(cat "$dir/P11.out")"; p12="$(cat "$dir/P12.out")"
  p13="$(cat "$dir/P13.out")"; p14="$(cat "$dir/P14.out")"
  p15="$(cat "$dir/P15.out")"; p16="$(cat "$dir/P16.out")"
  p17="$(cat "$dir/P17.out")"; p18="$(cat "$dir/P18.out")"

  [ "$p1" = "6" ] || \
    echo "P1: List.Sum([2,2,2]) gave '$p1', wanted 6 — the reserved qualifier does not resolve"

  ## THE EMISSION, AND THE ONLY PROBE THAT SEPARATES 67's (a) FROM ITS (b).
  ## `p2` is every module the compiled beam calls remotely. A lowered operation
  ## contributes OTP's own module (`lists`, 96 Q1); a resolved one contributes
  ## exactly the module it resolved to, and every reserved qualifier is a module
  ## B# would have to ship.
  case " $p2 " in
    ## Red rather than silent: see the probe. An unreadable beam and a beam
    ## calling nothing both produce an empty import list.
    *" BEAM-UNREADABLE "*)
      echo "P2: called_modules could not read the beam, so this probe read nothing — and reading nothing is what a correct answer looks like here" ;;
    ## The probe imports nothing, and every OTP module is lowercase, so any
    ## capitalised module here is one B# would have to ship — `List` and `Map`
    ## today, and every qualifier the standard environment adds (96) without
    ## this arm being edited.
    *" "[[:upper:]]*)
      echo "P2: the beam calls out to a capitalised module ('$p2') — a reserved qualifier names no module B# ships" ;;
    *" lists "*) ;;
    *) echo "P2: the beam does not call 'lists' ('$p2') — 96 Q1 lowers List.Sum to lists:sum/1, not to a generated local form" ;;
  esac

  ## P2's three arms over a program calling `Map`'s rows (F75).
  case " $p8 " in
    *" BEAM-UNREADABLE "*|*" NO-BEAM "*)
      echo "P8: called_modules could not read the Map probe's beam — it did not compile, or the chunk was unreadable" ;;
    *" "[[:upper:]]*)
      echo "P8: the Map probe's beam calls out to a capitalised module ('$p8') — \`Map\` names no module B# ships" ;;
    *" maps "*) ;;
    *) echo "P8: the Map probe's beam does not call 'maps' ('$p8') — 96 Q1 lowers Map.Merge to maps:merge/2, not to a generated local form" ;;
  esac

  case "$p3" in
    *reserved*) ;;
    *) echo "P3: 'module List' was not refused as a reserved name (got '$p3')" ;;
  esac
  ## The control for P3. 67 Q6 declined option (i) — burning the SEGMENT — so
  ## only the bare name is taken. A rule written against the whole dotted path
  ## satisfies P3 and is the decision the ticket did not take.
  case "$p4" in
    *error*) echo "P4: 'module Shop.List' was refused — 67 Q6 declined burning the path segment (got '$p4')" ;;
    *) ;;
  esac

  case "$p5" in
    *reserved*) ;;
    *) echo "P5: a namespace import shadowing the reserved 'List' was not refused at the call (got '$p5')" ;;
  esac
  ## 47's rule is a DIAGNOSTIC, not a refusal: the message hands over the fix.
  ## A message naming only the reserved word tells an author nothing to do.
  case "$p5" in
    *Shop.List*) ;;
    *) echo "P5: the collision did not print the full path as the fix (got '$p5')" ;;
  esac
  ## The cry-wolf control. A check that fires on every short qualifier satisfies
  ## P5 and has removed the namespace tier from the language.
  [ "$p6" = "6" ] || \
    echo "P6: a NON-reserved short qualifier gave '$p6', wanted 6 — the check fired on the namespace tier at large"

  case "$p7" in
    *Frobnicate*) ;;
    *) echo "P7: an operation the reserved qualifier lacks was not refused by name (got '$p7')" ;;
  esac
  case "$p7" in
    *"never imported"*|*"using List"*)
      echo "P7: the unknown operation fell through to the import advice — 'using List' can never work" ;;
    *) ;;
  esac

  ## THE PAIR. One program reads the marked form at a key the map holds and at
  ## one it does not, so a form that is right at one and wrong at the other
  ## cannot pass.
  [ "$p9" = "(7, :nothing)" ] || \
    echo "P9: Map.?Get at a present and a missing key gave '$p9', wanted (7, :nothing) — the marked form does not answer"
  ## The assertive half. `:nothing` here is a program that runs, which is why
  ## it needs a probe: the value is plausible and the design is the one 48 Q8
  ## declined.
  case "$p10" in
    *badkey*) ;;
    *) echo "P10: Map.Get at a missing key did not crash naming the key (got '$p10') — the plain form is the assertive one" ;;
  esac
  ## `?` is syntax for a form the compiler supplies, so a user's module has
  ## none. P6 is the control: the unmarked call on the same module.
  case "$p11" in
    *"second form"*) ;;
    *) echo "P11: a marked call on a user's module was not refused as having no second form (got '$p11')" ;;
  esac
  case "$p12" in
    *"\`List.Sum\` has no second form"*) ;;
    *) echo "P12: a marker on a one-form operation was not refused by the operation's own name (got '$p12')" ;;
  esac
  case "$p12" in
    *"no operation"*|*"never imported"*)
      echo "P12: the marker fell through to an unknown-operation or import message — there is no '?Sum' to look for" ;;
    *) ;;
  esac

  ## `List`'s pairs (F88). The two lists in one program: an answer right
  ## over one and wrong over the other cannot pass.
  [ "$p13" = "(3, 7, :nothing, :nothing)" ] || \
    echo "P13: List.?First and List.?Last over [3, 5, 7] and [] gave '$p13', wanted (3, 7, :nothing, :nothing)"
  case "$p14" in
    *crashed*) ;;
    *) echo "P14: List.First over [] did not crash (got '$p14') — the plain form is the assertive one" ;;
  esac
  case "$p15" in
    *crashed*) ;;
    *) echo "P15: List.Last over [] did not crash (got '$p15') — the plain form is the assertive one" ;;
  esac

  ## `Enum`'s pairs (F89).
  [ "$p16" = "(7, 7, 7, 5, :nothing)" ] || \
    echo "P16: Enum.?Max, ?MinBy, ?Find and ?At over [3, 7, 5], and ?Max over [], gave '$p16', wanted (7, 7, 7, 5, :nothing)"
  case "$p17" in
    *crashed*) ;;
    *) echo "P17: Enum.Max over [] did not crash (got '$p17') — the plain form is the assertive one" ;;
  esac
  case "$p18" in
    *"has no operation of that name"*) ;;
    *) echo "P18: List.Max was not refused as an operation List lacks (got '$p18') — it lives under Enum" ;;
  esac
}

# ---------------------------------------------------------------------------
# judge_qualifier DIR Q VALUE DOTTED FUNCTION... — the gate's opinion of one
# qualifier added since `Map`, read from `DIR/Q/{value,calls,bare,dotted,shadow}.out`.
# VALUE is what the probe's row prints, DOTTED what the user's own
# `Shop.Text.Q` prints, and each FUNCTION an OTP `module:function/arity` the
# compiled beam must import.
# ---------------------------------------------------------------------------
judge_qualifier() {
  local dir="$1" q="$2" want="$3" want_dotted="$4"; shift 4
  local value calls bare dotted shadow f
  value="$(cat "$dir/$q/value.out")"; calls="$(cat "$dir/$q/calls.out")"
  bare="$(cat "$dir/$q/bare.out")";   dotted="$(cat "$dir/$q/dotted.out")"
  shadow="$(cat "$dir/$q/shadow.out")"

  [ "$value" = "$want" ] || \
    echo "$q value: the probe gave '$value', wanted $want — the qualifier's rows do not resolve"

  case " $calls " in
    *" BEAM-UNREADABLE "*|*" NO-BEAM "*)
      echo "$q calls: could not read the probe's beam — it did not compile, or the chunk was unreadable" ;;
    *" "[[:upper:]]*)
      echo "$q calls: the beam calls out to a capitalised module ('$calls') — \`$q\` names no module B# ships" ;;
    *)
      for f in "$@"; do
        case " $calls " in
          *" $f "*) ;;
          *) echo "$q calls: the beam does not call $f ('$calls') — 96 Q1 lowers the row to OTP's own function" ;;
        esac
      done ;;
  esac

  case "$bare" in
    *reserved*) ;;
    *) echo "$q bare: 'module $q' was not refused as a reserved name (got '$bare')" ;;
  esac
  ## The control: 67 Q6 declined burning the path segment, and 96 Q6 took the
  ## same terms. ENG-455 names this exact path.
  [ "$dotted" = "$want_dotted" ] || \
    echo "$q dotted: 'module Shop.Text.$q' gave '$dotted', wanted $want_dotted — only the bare name is taken"

  case "$shadow" in
    *reserved*) ;;
    *) echo "$q shadow: a namespace import shadowing the reserved '$q' was not refused at the call (got '$shadow')" ;;
  esac
  case "$shadow" in
    *"Shop.Text.$q"*) ;;
    *) echo "$q shadow: the collision did not print the full path as the fix (got '$shadow')" ;;
  esac
}

# probe_qualifier DIR Q USE USE-ARG USER USER-CALL SHADOW — USE is module `U`
# calling Q's rows from `Go`, USER the user's own `Shop.Text.Q`, and SHADOW
# module `S`, which imports the namespace and writes the short qualifier.
# USER-CALL is unquoted on purpose: it is the function and its arguments.
probe_qualifier() {
  local dir="$1/$2" q="$2" use="$3" use_arg="$4" user="$5" user_call="$6" shadow="$7"
  mkdir -p "$dir/src/U" "$dir/src/Shop/Text/$q" "$dir/src/S" "$dir/bad/$q" "$dir/out"
  printf '%s' "$use"    > "$dir/src/U/U.bs"
  printf '%s' "$user"   > "$dir/src/Shop/Text/$q/$q.bs"
  printf '%s' "$shadow" > "$dir/src/S/S.bs"
  printf 'module %s\n\npublic int Go(int n)\nGo(n) -> n\n' "$q" > "$dir/bad/$q/$q.bs"

  "$BSC" --src-root "$dir/src" "$dir/src/U" Go "$use_arg" > "$dir/value.out" 2>&1 || true
  "$BSC" --src-root "$dir/src" -o "$dir/out" "$dir/src/U" >/dev/null 2>&1 || true
  ## As P2: an unreadable beam must be red, never an empty import list.
  if ! called_functions "$dir/out/U.beam" > "$dir/calls.out" 2>&1; then
    printf 'BEAM-UNREADABLE\n' > "$dir/calls.out"
  fi
  "$BSC" --src-root "$dir/bad" "$dir/bad/$q" Go 1 > "$dir/bare.out" 2>&1 || true
  # shellcheck disable=SC2086
  "$BSC" --src-root "$dir/src" "$dir/src/Shop/Text/$q" $user_call > "$dir/dotted.out" 2>&1 || true
  "$BSC" --src-root "$dir/src" "$dir/src/S" Go 1 > "$dir/shadow.out" 2>&1 || true
}

# The qualifiers added since `Map`, one probe and one judgement each.
probe_added() {
  probe_qualifier "$1" String \
    'module U

public list<string> Go(string s)
Go(s) -> String.Split(String.Replace(s, ";", ","), ",")
' '"a;b;c,d"' \
    'module Shop.Text.String

public int Split(int n)
Split(n) -> n + 6
' 'Split 1' \
    'module S

using Shop.Text

public int Go(int n)
Go(n) -> String.Split(n)
'
  probe_qualifier "$1" Int \
    'module U

public int Go(string s)
Go(s) -> Int.FromString(s)
' '"42"' \
    'module Shop.Text.Int

public int FromString(int n)
FromString(n) -> n + 6
' 'FromString 1' \
    'module S

using Shop.Text

public int Go(int n)
Go(n) -> Int.FromString(n)
'
  ## The same program over text that is no integer: what it raises is ticket
  ## 123's answer, and none of the five outputs above can see it.
  "$BSC" --src-root "$1/Int/src" "$1/Int/src/U" Go '"1x"' > "$1/Int/crash.out" 2>&1 || true
  ## The second form over the same text: a conversion's is a `result` whose
  ## failure carries the text (ticket 97 Q2), not `:nothing` and not a crash.
  mkdir -p "$1/Int/src/V"
  printf '%s' 'module V

public result<int, string> Go(string s)
Go(s) -> Int.?FromString(s)
' > "$1/Int/src/V/V.bs"
  "$BSC" --src-root "$1/Int/src" "$1/Int/src/V" Go '"1x"' > "$1/Int/second.out" 2>&1 || true

  ## Three even and three odd numbers, so the keys tie: a sort that is not
  ## stable shows in the value.
  probe_qualifier "$1" Enum \
    'module U

public list<int> Go(list<int> xs)
Go(xs) -> Enum.SortBy(xs, x => x % 2)
' '[5,3,2,6,1,4]' \
    'module Shop.Text.Enum

public int SortBy(int n)
SortBy(n) -> n + 6
' 'SortBy 1' \
    'module S

using Shop.Text

public int Go(int n)
Go(n) -> Enum.SortBy(n)
'
  ## An argument that may be a list or a map: `Enum` picks its row when the
  ## program is compiled (ticket 96 Q5), and none of the five outputs asks.
  mkdir -p "$1/Enum/src/T"
  printf '%s' 'module T

public list<int> Go(list<int> | map<string, int> xs)
Go(xs) -> Enum.SortBy(xs, x => x)
' > "$1/Enum/src/T/T.bs"
  "$BSC" --src-root "$1/Enum/src" "$1/Enum/src/T" Go '[1]' > "$1/Enum/kinds.out" 2>&1 || true
  ## Numbering: the item first and the count from 0 are what ticket 126
  ## decided, and OTP's `lists:enumerate/1` answers neither way.
  mkdir -p "$1/Enum/src/I"
  printf '%s' 'module I

public list<(string, int)> Go(list<string> xs)
Go(xs) -> Enum.WithIndex(xs)
' > "$1/Enum/src/I/I.bs"
  "$BSC" --src-root "$1/Enum/src" "$1/Enum/src/I" Go '["a","b"]' > "$1/Enum/index.out" 2>&1 || true
  ## One operation over both kinds on one line: the inner call is handed a map
  ## and answers a list (ticket 129), which the outer call is handed.
  mkdir -p "$1/Enum/src/B"
  printf '%s' 'module B

public list<int> Go(map<string, int> counts)
Go(counts) -> Enum.Map(Enum.Map(counts, (sku, n) => n * 2), n => n + 1)
' > "$1/Enum/src/B/B.bs"
  "$BSC" --src-root "$1/Enum/src" "$1/Enum/src/B" Go '#{<<"nut">> => 2, <<"bolt">> => 5}' > "$1/Enum/both.out" 2>&1 || true

  ## The file is five ASCII bytes with no newline, so the value is one line.
  mkdir -p "$1/File"
  printf 'hello' > "$1/File/hello.txt"
  probe_qualifier "$1" File \
    'module U

public binary Go(string path)
Go(path) -> File.Read(path)
' "\"$1/File/hello.txt\"" \
    'module Shop.Text.File

public int Read(int n)
Read(n) -> n + 6
' 'Read 1' \
    'module S

using Shop.Text

public int Go(int n)
Go(n) -> File.Read(n)
'
  ## The same program over a path that is not there: what it raises is ticket
  ## 127 Q2's answer. The path is fixed, so no temporary directory is in the line.
  "$BSC" --src-root "$1/File/src" "$1/File/src/U" Go '"/no/such/file.txt"' > "$1/File/crash.out" 2>&1 || true

  ## Exercise `Set.FromList`, `Set.Union`, `Set.Has`, `Set.Size`, and `Set.ToList`
  ## together: one element in and one out so a bad `Has` or unswapped arg order
  ## shows, union overlap so duplicates collapse, and sorted `ToList` for order.
  probe_qualifier "$1" Set \
    'module U

public (list<bool>, int, list<string>) Go(list<string> names)
Go(names) ->
    var s = Set.Union(Set.FromList(names), Set.FromList(["b", "c"]))
    ([Set.Has(s, n) for n in ["b", "z"]], Set.Size(s), List.Sort(Set.ToList(s)))
' '["a","b"]' \
    'module Shop.Text.Set

public int Has(int n)
Has(n) -> n + 6
' 'Has 1' \
    'module S

using Shop.Text

public int Go(int n)
Go(n) -> Set.Has(n)
'
  ## What a set is called where the compiler names a type (ticket 128).
  mkdir -p "$1/Set/src/N"
  printf '%s' 'module N

public int Go(list<string> names)
Go(names) -> Set.FromList(names)
' > "$1/Set/src/N/N.bs"
  "$BSC" --src-root "$1/Set/src" "$1/Set/src/N" Go '["a"]' > "$1/Set/named.out" 2>&1 || true

  ## Every `Heap` row at once. Entries go in out of order, one twice, and two
  ## share a priority, so a heap ordered by element, one that keeps a repeated
  ## entry, and one that loses `Put` each show in the value; the second half is
  ## `?Pop` of the empty heap written as the literal it is (ticket 143).
  probe_qualifier "$1" Heap \
    'module U

public (list<(string, int)>, option<(string, int, heap<string, int>)>) Go(list<(string, int)> due)
Go(due) -> (Drain(Heap.Put(Heap.FromList(due), "c", 1)), Heap.?Pop((0, :nil)))

list<(string, int)> Drain(heap<string, int> h)
Drain(h) -> Heap.?Pop(h) switch {
    (e, p, rest) => [(e, p), ..Drain(rest)],
    :nothing     => []
}
' '[("a",3),("b",1),("a",3)]' \
    'module Shop.Text.Heap

public int Put(int n)
Put(n) -> n + 6
' 'Put 1' \
    'module S

using Shop.Text

public int Go(int n)
Go(n) -> Heap.Put(n)
'
  ## What a heap is called where the compiler names a type (ticket 143), and
  ## the plain form over an empty heap, which crashes (ticket 142 Q4, 48 Q8).
  mkdir -p "$1/Heap/src/N" "$1/Heap/src/E"
  printf '%s' 'module N

public int Go(list<(string, int)> due)
Go(due) -> Heap.FromList(due)
' > "$1/Heap/src/N/N.bs"
  "$BSC" --src-root "$1/Heap/src" "$1/Heap/src/N" Go '[("a",1)]' > "$1/Heap/named.out" 2>&1 || true
  printf '%s' 'module E

public (string, int, heap<string, int>) Go(list<(string, int)> due)
Go(due) -> Heap.Pop(Heap.FromList(due))
' > "$1/Heap/src/E/E.bs"
  "$BSC" --src-root "$1/Heap/src" "$1/Heap/src/E" Go '[]' > "$1/Heap/crash.out" 2>&1 || true
}

## The probe's text holds two `;` and one `,`, so each row's `all` shows in the
## value: `Replace` lowered with `leading` leaves a `;` in a piece, and `Split`
## lowered with it leaves a `,`.
judge_string() {
  judge_qualifier "$1" String '["a", "b", "c", "d"]' 7 string:split/3 string:replace/4
}

## `Int.FromString` of text that is no integer raises the tagged pair
## `(:badarg, text)` (ticket 123), which `bsc` prints as its tag and detail.
judge_int() {
  local crash second
  judge_qualifier "$1" Int 42 7 erlang:binary_to_integer/1
  crash="$(cat "$1/Int/crash.out")"
  [ "$crash" = 'crashed: badarg "1x"' ] || \
    echo "Int crash: Int.FromString of \"1x\" gave '$crash', wanted 'crashed: badarg \"1x\"' — ticket 123 raises the tagged pair naming the text"
  second="$(cat "$1/Int/second.out")"
  [ "$second" = '(:error, "1x")' ] || \
    echo "Int second: Int.?FromString of \"1x\" gave '$second', wanted '(:error, \"1x\")' — ticket 97 Q2 answers the text it could not read"
}

## `Enum.SortBy` is a Schwartzian transform over `lists:keysort/2`, which
## evaluates `Key` once per element and keeps equal keys in order (ticket 124).
## `Enum.WithIndex` gives the item and then its place, from 0 (ticket 126).
## `Enum.Map` has a row over a list and one over a map, which answers a list
## of what its function gave for each entry (ticket 129).
judge_enum() {
  local kinds index both
  judge_qualifier "$1" Enum '[2, 6, 4, 5, 3, 1]' 7 lists:keysort/2
  kinds="$(cat "$1/Enum/kinds.out")"
  case "$kinds" in
    *"may be a list or a map"*) ;;
    *) echo "Enum kinds: an argument typed list | map was not refused naming both (got '$kinds') — 96 Q5 chooses the row when the program is compiled" ;;
  esac
  index="$(cat "$1/Enum/index.out")"
  [ "$index" = '[("a", 0), ("b", 1)]' ] || \
    echo "Enum index: Enum.WithIndex of [\"a\", \"b\"] gave '$index', wanted '[(\"a\", 0), (\"b\", 1)]' — ticket 126 gives the item first and counts from 0"
  both="$(cat "$1/Enum/both.out")"
  [ "$both" = '[11, 5]' ] || \
    echo "Enum both: Enum.Map over a map and then over the list it answered gave '$both', wanted '[11, 5]' — ticket 129 answers a list, one item for each entry"
}

## `File.Read` of a path that cannot be read raises the pair of OTP's reason
## and the path (ticket 127 Q2), which `bsc` prints as its tag and detail.
judge_file() {
  local crash
  judge_qualifier "$1" File '"hello"' 7 file:read_file/1
  crash="$(cat "$1/File/crash.out")"
  [ "$crash" = 'crashed: enoent "/no/such/file.txt"' ] || \
    echo "File crash: File.Read of a path that is not there gave '$crash', wanted 'crashed: enoent \"/no/such/file.txt\"' — ticket 127 Q2 raises the pair of OTP's reason and the path"
}

## A set is the map OTP's `sets` builds (ticket 128). The rows are `maps`'
## functions over that map and never `sets`' own: `sets:set()` is opaque, so
## Dialyzer refuses an emitted spec that says map beside a `sets` call. A
## diagnostic names the type as its author wrote it.
judge_set() {
  local named
  judge_qualifier "$1" Set '([:true, :false], 3, ["a", "b", "c"])' 7 maps:from_keys/2 maps:merge/2 maps:keys/1
  case " $(cat "$1/Set/calls.out") " in
    *" sets:"*) echo "Set calls: the beam calls into sets, whose opaque type Dialyzer holds against a spec that says map" ;;
  esac
  named="$(cat "$1/Set/named.out")"
  case "$named" in
    *"set<string>"*) ;;
    *) echo "Set named: a set returned where an int is declared was not named set<string> (got '$named') — ticket 128 writes the map from T to [] as set<T>" ;;
  esac
}

## A heap is the tuple OTP's `gb_sets` builds over `{P, E}` (tickets 142 and
## 143). Each row reaches `gb_sets` through a literal `erlang:apply/3`, which
## `erlc` folds into the direct call, so the beam imports `gb_sets`' own
## functions and never `apply`. A beam cannot show whether the source called
## `gb_sets` directly, which Dialyzer refuses: `spec-check.sh` reads
## `examples/Retries` for that.
judge_heap() {
  local calls named crash
  judge_qualifier "$1" Heap '([("b", 1), ("c", 1), ("a", 3)], :nothing)' 7 \
    gb_sets:from_list/1 gb_sets:add_element/2 gb_sets:take_smallest/1 gb_sets:is_empty/1
  calls="$(cat "$1/Heap/calls.out")"
  case " $calls " in
    *" erlang:apply/3 "*) echo "Heap calls: the beam calls erlang:apply/3 ('$calls') — the rows hand apply a literal module and function, which erlc folds into the direct call" ;;
  esac
  named="$(cat "$1/Heap/named.out")"
  case "$named" in
    *"heap<string, int>"*) ;;
    *) echo "Heap named: a heap returned where an int is declared was not named heap<string, int> (got '$named') — ticket 143 writes gb_sets' tuple over (P, E) as heap<E, P>" ;;
  esac
  crash="$(cat "$1/Heap/crash.out")"
  case "$crash" in
    *crashed*function_clause*) ;;
    *) echo "Heap crash: Heap.Pop of an empty heap gave '$crash', wanted gb_sets' own function_clause crash — the plain form of 48 Q8's pair never answers for nothing" ;;
  esac
}

judge_added() {
  judge_string "$1"
  judge_int "$1"
  judge_enum "$1"
  judge_file "$1"
  judge_set "$1"
  judge_heap "$1"
}

# ---------------------------------------------------------------------------
# probe — one directory per module, which F15 requires: a module's declaration
# and its path are the same name written twice, so a shared `src/` is refused
# before any of this gate's opinions are reached.
# ---------------------------------------------------------------------------
probe() {
  local dir="$1"
  mkdir -p "$dir/src/P" "$dir/src/Shop/List" "$dir/src/Shop/Ints" \
           "$dir/src/R" "$dir/src/Q" "$dir/bad/List" "$dir/out"

  printf 'module P\n\npublic int Go(int n)\nGo(n) -> List.Sum([n, n, n])\n' \
    > "$dir/src/P/P.bs"
  printf 'module Shop.List\n\npublic int Sum(list<int> xs, int acc)\nSum([], acc) -> acc\nSum([x, ..rest], acc) -> Sum(rest, acc + x)\n' \
    > "$dir/src/Shop/List/List.bs"
  printf 'module Shop.Ints\n\npublic int Sum(list<int> xs, int acc)\nSum([], acc) -> acc\nSum([x, ..rest], acc) -> Sum(rest, acc + x)\n' \
    > "$dir/src/Shop/Ints/Ints.bs"
  printf 'module R\n\nusing Shop\n\npublic int Go(int n)\nGo(n) -> List.Sum([n, n, n], 0)\n' \
    > "$dir/src/R/R.bs"
  printf 'module Q\n\nusing Shop\n\npublic int Go(int n)\nGo(n) -> Ints.Sum([n, n, n], 0)\n' \
    > "$dir/src/Q/Q.bs"
  printf 'module List\n\npublic int Go(int n)\nGo(n) -> n\n' \
    > "$dir/bad/List/List.bs"

  "$BSC" --src-root "$dir/src" "$dir/src/P" Go 2 > "$dir/P1.out" 2>&1 || true

  ## P2 compiles rather than runs, because the subject is the ARTEFACT. `-o` is
  ## what makes the beam readable; the run above never writes one out.
  "$BSC" --src-root "$dir/src" -o "$dir/out" "$dir/src/P" >/dev/null 2>&1 || true
  ## `|| true` HERE WOULD MAKE P2 VACUOUS, and P2 is the only probe that
  ## separates 67's (a) from its (b). `called_modules` reads the beam's import
  ## chunk; if it cannot — no beam, a chunk it does not understand, a `beam_lib`
  ## error — it writes nothing, and an EMPTY IMPORT LIST IS EXACTLY WHAT A
  ## CORRECTLY INLINED OPERATION PRODUCES. The judge below would fall through its
  ## `case` to the passing arm and the gate would go green having read nothing.
  ## That is be6307b's shape, and a 2026-09-04 sweep for swallowed statuses is
  ## what found it here.
  if ! called_modules "$dir/out/P.beam" > "$dir/P2.out" 2>&1; then
    printf 'BEAM-UNREADABLE\n' > "$dir/P2.out"
  fi

  "$BSC" --src-root "$dir/bad" "$dir/bad/List" Go 1 > "$dir/P3.out" 2>&1 || true
  "$BSC" --src-root "$dir/src" "$dir/src/Shop/List" Sum '[1]' 0 > "$dir/P4.out" 2>&1 || true
  "$BSC" --src-root "$dir/src" "$dir/src/R" Go 2 > "$dir/P5.out" 2>&1 || true
  "$BSC" --src-root "$dir/src" "$dir/src/Q" Go 2 > "$dir/P6.out" 2>&1 || true

  printf 'module P\n\npublic int Go(int n)\nGo(n) -> List.Frobnicate([n])\n' \
    > "$dir/src/P/P.bs"
  "$BSC" --src-root "$dir/src" "$dir/src/P" Go 2 > "$dir/P7.out" 2>&1 || true

  ## P8: as P2, over `Map`'s rows. The same unreadable-beam rule applies.
  mkdir -p "$dir/src/M" "$dir/mout"
  ## Rows whose import survives erlc: `maps:put/3` compiles to an instruction.
  printf 'module M\n\npublic int Go(int n)\nGo(n) -> Map.Size(Map.Merge(Map.FromList([(1, n)]), Map.FromList([(2, n)])))\n' \
    > "$dir/src/M/M.bs"
  "$BSC" --src-root "$dir/src" -o "$dir/mout" "$dir/src/M" >/dev/null 2>&1 || true
  if ! called_modules "$dir/mout/M.beam" > "$dir/P8.out" 2>&1; then
    printf 'BEAM-UNREADABLE\n' > "$dir/P8.out"
  fi

  ## P9 to P12: the pair. Each program is a module of its own, per F15.
  mkdir -p "$dir/src/G" "$dir/src/H" "$dir/src/U" "$dir/src/O"
  ## The missing key arrives as an argument. Written as a literal it is a key
  ## the map's type cannot hold, and the call is refused before it runs
  ## (ticket 118 Q5), which is a different rule from the one probed here.
  printf 'module G\n\npublic (option<int>, option<int>) Go(int n, int k)\nGo(n, k) -> (Map.?Get(Map.FromList([(1, n)]), 1), Map.?Get(Map.FromList([(1, n)]), k))\n' \
    > "$dir/src/G/G.bs"
  printf 'module H\n\npublic int Go(int n, int k)\nGo(n, k) -> Map.Get(Map.FromList([(1, n)]), k)\n' \
    > "$dir/src/H/H.bs"
  printf 'module U\n\nusing Shop\n\npublic int Go(int n)\nGo(n) -> Ints.?Sum([n, n, n], 0)\n' \
    > "$dir/src/U/U.bs"
  printf 'module O\n\npublic int Go(int n)\nGo(n) -> List.?Sum([n, n, n])\n' \
    > "$dir/src/O/O.bs"
  "$BSC" --src-root "$dir/src" "$dir/src/G" Go 7 2 > "$dir/P9.out" 2>&1 || true
  "$BSC" --src-root "$dir/src" "$dir/src/H" Go 7 2 > "$dir/P10.out" 2>&1 || true
  "$BSC" --src-root "$dir/src" "$dir/src/U" Go 2 > "$dir/P11.out" 2>&1 || true
  "$BSC" --src-root "$dir/src" "$dir/src/O" Go 2 > "$dir/P12.out" 2>&1 || true

  ## P13 to P15: `List`'s pairs. The empty list arrives as an argument, so the
  ## checker never reads it as a literal.
  mkdir -p "$dir/src/FL" "$dir/src/FP" "$dir/src/LP"
  printf 'module FL\n\npublic (option<int>, option<int>, option<int>, option<int>) Go(list<int> xs, list<int> ys)\nGo(xs, ys) -> (List.?First(xs), List.?Last(xs), List.?First(ys), List.?Last(ys))\n' \
    > "$dir/src/FL/FL.bs"
  printf 'module FP\n\npublic int Go(list<int> xs)\nGo(xs) -> List.First(xs)\n' \
    > "$dir/src/FP/FP.bs"
  printf 'module LP\n\npublic int Go(list<int> xs)\nGo(xs) -> List.Last(xs)\n' \
    > "$dir/src/LP/LP.bs"
  "$BSC" --src-root "$dir/src" "$dir/src/FL" Go '[3,5,7]' '[]' > "$dir/P13.out" 2>&1 || true
  "$BSC" --src-root "$dir/src" "$dir/src/FP" Go '[]' > "$dir/P14.out" 2>&1 || true
  "$BSC" --src-root "$dir/src" "$dir/src/LP" Go '[]' > "$dir/P15.out" 2>&1 || true

  ## P16 to P18: `Enum`'s pairs, and `List.Max` refused.
  mkdir -p "$dir/src/EQ" "$dir/src/EP" "$dir/src/LM"
  printf 'module EQ\n\npublic (option<int>, option<int>, option<int>, option<int>, option<int>) Go(list<int> xs, list<int> ys)\nGo(xs, ys) -> (Enum.?Max(xs), Enum.?MinBy(xs, x => 0 - x), Enum.?Find(xs, x => x > 4), Enum.?At(xs, 0 - 1), Enum.?Max(ys))\n' \
    > "$dir/src/EQ/EQ.bs"
  printf 'module EP\n\npublic int Go(list<int> xs)\nGo(xs) -> Enum.Max(xs)\n' \
    > "$dir/src/EP/EP.bs"
  printf 'module LM\n\npublic int Go(list<int> xs)\nGo(xs) -> List.Max(xs)\n' \
    > "$dir/src/LM/LM.bs"
  "$BSC" --src-root "$dir/src" "$dir/src/EQ" Go '[3,7,5]' '[]' > "$dir/P16.out" 2>&1 || true
  "$BSC" --src-root "$dir/src" "$dir/src/EP" Go '[]' > "$dir/P17.out" 2>&1 || true
  "$BSC" --src-root "$dir/src" "$dir/src/LM" Go '[3,7,5]' > "$dir/P18.out" 2>&1 || true
}

# Every module the beam calls remotely, from its own import chunk.
#
# RUN FROM A DIRECTORY THAT IS NOT `compiler/`. A bare `erl` started inside
# `compiler/` picks up the `C.beam` in the build tree ahead of stdlib's own `c`
# module and dies before evaluating anything — this repo's standing trap, and the
# reason `cd` here is deliberate rather than incidental.
called_modules() {
  local beam="$1"
  ( cd / && erl -noshell -eval '
      [B] = init:get_plain_arguments(),
      case beam_lib:chunks(B, [imports]) of
        {ok, {_, [{imports, Is}]}} ->
          io:format("~s~n", [lists:join(" ", [atom_to_list(M)
                                              || M <- lists:usort([X || {X,_,_} <- Is])])]);
        _ -> io:format("NO-BEAM~n")
      end,
      halt(0).' -- "$beam" 2>/dev/null ) || echo "NO-BEAM"
}

# Every function the beam calls remotely, as `module:function/arity`.
called_functions() {
  local beam="$1"
  ( cd / && erl -noshell -eval '
      [B] = init:get_plain_arguments(),
      case beam_lib:chunks(B, [imports]) of
        {ok, {_, [{imports, Is}]}} ->
          io:format("~s~n", [lists:join(" ", [io_lib:format("~s:~s/~p", [M, F, A])
                                              || {M, F, A} <- lists:usort(Is)])]);
        _ -> io:format("NO-BEAM~n")
      end,
      halt(0).' -- "$beam" 2>/dev/null ) || echo "NO-BEAM"
}

# ---------------------------------------------------------------------------
# --self-test — eighty-four defects and seven correct forms.
#
# A check that fires on everything passes the red half and is worthless, so the
# green half is not optional. Four of the eighty-four are CRY-WOLF stubs: they
# satisfy a red probe by being too aggressive, which is the failure mode a gate
# written only from the refusals cannot see.
# ---------------------------------------------------------------------------
if [ "${1:-}" = "--self-test" ]; then
  W="$(mktemp -d)"; trap 'rm -rf "$W"' EXIT
  fail=0
  RESERVED="error: \`List\` is a reserved qualifier"
  COLLIDE="error: \`List\` is a reserved qualifier and \`using Shop\` also short-qualifies \`Shop.List\` to it; write \`Shop.List.Sum\` in full"
  NOOP="error: \`List\` has no operation \`Frobnicate/1\`"
  NOPAIR="error: Go calls Ints.?Sum, and \`?\` marks a standard operation's second form"
  ONEFORM="error: Go calls List.?Sum, and \`List.Sum\` has no second form"
  stub() {
    mkdir -p "$W/$1"
    printf '%s' "$2" > "$W/$1/P1.out"; printf '%s' "$3" > "$W/$1/P2.out"
    printf '%s' "$4" > "$W/$1/P3.out"; printf '%s' "$5" > "$W/$1/P4.out"
    printf '%s' "$6" > "$W/$1/P5.out"; printf '%s' "$7" > "$W/$1/P6.out"
    printf '%s' "$8" > "$W/$1/P7.out"; printf '%s' "${9:-erlang maps}" > "$W/$1/P8.out"
    ## The pair's probes default to the correct form, so each stub above P9
    ## stays red on its own defect alone; `pair` overrides one of them.
    printf '%s' "(7, :nothing)" > "$W/$1/P9.out"
    printf '%s' "crashed: badkey 2" > "$W/$1/P10.out"
    printf '%s' "$NOPAIR" > "$W/$1/P11.out"
    printf '%s' "$ONEFORM" > "$W/$1/P12.out"
    printf '%s' "(3, 7, :nothing, :nothing)" > "$W/$1/P13.out"
    printf '%s' "crashed: error:badarg" > "$W/$1/P14.out"
    printf '%s' "crashed: error:function_clause" > "$W/$1/P15.out"
    printf '%s' "(7, 7, 7, 5, :nothing)" > "$W/$1/P16.out"
    printf '%s' "crashed: error:function_clause" > "$W/$1/P17.out"
    printf '%s' "error: Go calls List.Max/1, and \`List\` has no operation of that name" > "$W/$1/P18.out"
  }
  ## pair NAME PROBE OUTPUT — the correct form with one of P9 to P18 replaced.
  pair() {
    stub "$1" "6" "erlang lists" "$RESERVED" "1" "$COLLIDE" "6" "$NOOP"
    printf '%s' "$3" > "$W/$1/$2.out"
  }
  #                 P1    P2                 P3          P4  P5         P6   P7      P8 (default "erlang maps")
  stub good         "6"   "erlang lists"     "$RESERVED" "1" "$COLLIDE" "6"  "$NOOP"
  ## 67's (a) WEARING (b)'s OUTPUT — the over-informed stub. Right answer,
  ## wrong design, and only P2 can see it.
  stub shipped_module "6" "List erlang lists" "$RESERVED" "1" "$COLLIDE" "6"  "$NOOP"
  ## The same shape under `Map`, which had no operation when this stub was written.
  stub shipped_map    "6" "Map erlang lists"  "$RESERVED" "1" "$COLLIDE" "6"  "$NOOP"
  ## A qualifier ticket 96 added after this stub was written (F78 built its
  ## first row), which a list of the names of that day would have missed.
  stub shipped_enum   "6" "Enum erlang lists" "$RESERVED" "1" "$COLLIDE" "6"  "$NOOP"
  ## F32's lowering, which 96 Q1 replaced: the right value from a generated
  ## local walker, and no call into OTP.
  stub generated_local "6" "erlang"           "$RESERVED" "1" "$COLLIDE" "6"  "$NOOP"
  ## Clause 2 absent — measured to be today's state, so this is the stub that
  ## proves the gate would have caught the eight days 48's reservation sat unbuilt.
  stub no_reservation "6" "erlang lists"     "1"         "1" "$COLLIDE" "6"  "$NOOP"
  ## CRY-WOLF: burning the path segment, which is the option 67 Q6 declined.
  stub over_reserved  "6" "erlang lists"     "$RESERVED" "error: \`List\` is a reserved qualifier" \
                                                             "$COLLIDE" "6"  "$NOOP"
  ## Clause 3 absent — the namespace import silently wins, which is Elixir's
  ## clobber and the thing 67 refused.
  stub no_collision   "6" "erlang lists"     "$RESERVED" "1" "6"        "6"  "$NOOP"
  ## CRY-WOLF: the collision check fires on every short qualifier, removing the
  ## namespace tier from the language while satisfying P5.
  stub collides_wide  "6" "erlang lists"     "$RESERVED" "1" "$COLLIDE" \
                             "error: \`Ints\` is a reserved qualifier" "$NOOP"
  ## The unknown operation falls through to the import advice.
  stub stale_advice   "6" "erlang lists"     "$RESERVED" "1" "$COLLIDE" "6" \
                             "error: List is called but never imported"
  ## P8, F75: a `Map` row resolved to a shipped `Map` module, and one lowered
  ## to a generated local walker. The first eight stubs default P8 to the
  ## correct "erlang maps".
  stub shipped_map_row "6" "erlang lists"    "$RESERVED" "1" "$COLLIDE" "6" "$NOOP" "Map erlang"
  stub generated_map   "6" "erlang lists"    "$RESERVED" "1" "$COLLIDE" "6" "$NOOP" "erlang"
  ## Master before F75: `Map` had no operation, so the probe never compiled.
  stub no_map_rows     "6" "erlang lists"    "$RESERVED" "1" "$COLLIDE" "6" "$NOOP" "BEAM-UNREADABLE"

  ## The pair. Trunk before F81: the `?` did not parse after a dot.
  pair no_marker           P9  "error: syntax error before: '?'"
  ## The marker parsed and lowered to the plain form: a crash where the
  ## author asked for an answer.
  pair marker_crashes      P9  "crashed: badkey 2"
  ## The non-preferred half shipped alone: a missing key reads as absent,
  ## silently, which is the workaround's defect (48l) under a decided name.
  pair plain_answers       P10 ":nothing"
  ## The marker dropped on a user's module, so `Ints.?Sum` ran `Ints.Sum`.
  pair user_marker_ignored P11 "6"
  ## Refused, but as a function the module lacks: it sends the author to
  ## declare one, and no declaration can be marked.
  pair user_marker_as_name P11 "error: Go calls Ints.?Sum/2, and Shop.Ints declares no function of that name"
  ## The marker dropped on a one-form operation, so `List.?Sum` ran `List.Sum`.
  pair one_form_ignored    P12 "6"
  ## Refused through the unknown-operation path, naming `?Sum`.
  pair one_form_as_unknown P12 "error: Go calls List.?Sum/1, and \`List\` has no operation of that name"
  ## CRY-WOLF: the refusal fires on every call to a user's module, marked or
  ## not, satisfying P11 while taking the namespace tier's calls away.
  pair marker_refuses_wide P6  "$NOPAIR"

  ## `List`'s pairs (F88). Trunk before F88: neither form has a row.
  pair list_pair_absent    P13 "error: Go calls List.?First/1, and \`List\` has no operation of that name"
  pair list_plain_absent   P14 "error: Go calls List.First/1, and \`List\` has no operation of that name"
  ## `?Last` lowered as `?First`: plausible values, the wrong end.
  pair list_last_as_first  P13 "(3, 3, :nothing, :nothing)"
  ## The marker lowered to the plain form, which crashes on `[]`.
  pair list_marker_crashes P13 "crashed: error:badarg"
  ## The non-preferred half shipped as the plain name.
  pair list_first_answers  P14 ":nothing"
  pair list_last_answers   P15 ":nothing"

  ## `Enum`'s pairs (F89). Trunk before F89: no row under `Enum`.
  pair enum_pair_absent    P16 "error: Go calls Enum.?Max/1, and \`Enum\` has no operation of that name"
  ## `?MinBy` comparing the elements, not the keys: the smallest element.
  pair enum_by_elements    P16 "(7, 3, 7, 5, :nothing)"
  ## `?Find` answering the last match, and `?At` counting a negative index
  ## from the front (`-1` is no place, so it found nothing).
  pair enum_find_last      P16 "(7, 7, 5, 5, :nothing)"
  pair enum_at_from_front  P16 "(7, 7, 7, :nothing, :nothing)"
  ## The marked form shipped as the plain name.
  pair enum_max_answers    P17 ":nothing"
  ## The six shipped under `List` as well, against ticket 138.
  pair list_max_accepted   P18 "7"

  for bad in shipped_module shipped_map shipped_enum generated_local no_reservation over_reserved \
             no_collision collides_wide stale_advice shipped_map_row generated_map no_map_rows \
             no_marker marker_crashes plain_answers user_marker_ignored user_marker_as_name \
             one_form_ignored one_form_as_unknown marker_refuses_wide \
             list_pair_absent list_plain_absent list_last_as_first list_marker_crashes \
             list_first_answers list_last_answers \
             enum_pair_absent enum_by_elements enum_find_last enum_at_from_front \
             enum_max_answers list_max_accepted; do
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

  ## judge_qualifier, over `String` as the real run judges it. `q_no_rows` is
  ## master before F76, where four outputs differ. Every other stub is the
  ## correct form with one output changed, so each of the five opinions is seen
  ## red on its own.
  Q_VALUE='["a", "b", "c", "d"]'
  Q_CALLS="erlang:get_module_info/1 erlang:get_module_info/2 string:replace/4 string:split/3 unicode:characters_to_binary/1"
  Q_BARE="error: \`String\` is a reserved qualifier, so no module may be called it"
  Q_SHADOW="error: Go calls String.Split, and \`String\` means two things here
  \`String\` is a reserved qualifier — the compiler's own operations —
  and a \`using\` line also short-qualifies these to it:
    Shop.Text.String.Split(...)"
  qstub() {
    mkdir -p "$W/$1/String"
    printf '%s' "$2" > "$W/$1/String/value.out"; printf '%s' "$3" > "$W/$1/String/calls.out"
    printf '%s' "$4" > "$W/$1/String/bare.out";  printf '%s' "$5" > "$W/$1/String/dotted.out"
    printf '%s' "$6" > "$W/$1/String/shadow.out"
  }
  #                      value       calls       bare       dotted  shadow
  qstub q_good           "$Q_VALUE"  "$Q_CALLS"  "$Q_BARE"  "7"     "$Q_SHADOW"
  ## Master before F76: `String` was an unimported module, so nothing compiled,
  ## `module String` did, and the namespace import won the call.
  qstub q_no_rows        "error: String is called but never imported" "BEAM-UNREADABLE" \
                                                 "1"        "7"     "7"
  ## The right value from a `String` module B# would have to ship.
  qstub q_shipped        "$Q_VALUE"  "String:split/2 erlang:get_module_info/1" \
                                                 "$Q_BARE"  "7"     "$Q_SHADOW"
  ## The right value from a walker the compiler wrote, with no call into `string`.
  qstub q_generated      "$Q_VALUE"  "erlang:get_module_info/1 erlang:get_module_info/2" \
                                                 "$Q_BARE"  "7"     "$Q_SHADOW"
  ## One row lowered and the other not: each named function is wanted.
  qstub q_half_lowered   "$Q_VALUE"  "erlang:get_module_info/1 string:split/3" \
                                                 "$Q_BARE"  "7"     "$Q_SHADOW"
  ## Byte rows: the right value on ASCII, from `binary` and not `string`.
  qstub q_byte_rows      "$Q_VALUE"  "binary:replace/4 binary:split/3 erlang:get_module_info/1" \
                                                 "$Q_BARE"  "7"     "$Q_SHADOW"
  ## `Split` lowered with `leading` where 96 Q1 wrote `all`: the import is the
  ## same `string:split/3`, and only the answer differs.
  qstub q_first_cut_only '["a", "b,c,d"]' "$Q_CALLS" "$Q_BARE" "7"  "$Q_SHADOW"
  ## `Replace` lowered with `leading` where ticket 122 decided `all`: the same
  ## `string:replace/4`, and a `;` left in a piece.
  qstub q_first_replaced_only '["a", "b;c", "d"]' "$Q_CALLS" "$Q_BARE" "7" "$Q_SHADOW"
  ## The rows built and the name left free.
  qstub q_not_reserved   "$Q_VALUE"  "$Q_CALLS"  "1"        "7"     "$Q_SHADOW"
  ## CRY-WOLF: the path segment burnt, which 67 Q6 declined.
  qstub q_over_reserved  "$Q_VALUE"  "$Q_CALLS"  "$Q_BARE"  "$Q_BARE" "$Q_SHADOW"
  ## The namespace import silently wins the short qualifier.
  qstub q_no_collision   "$Q_VALUE"  "$Q_CALLS"  "$Q_BARE"  "7"     "7"
  ## Refused, with nothing an author can write instead.
  qstub q_no_path        "$Q_VALUE"  "$Q_CALLS"  "$Q_BARE"  "7" \
                         "error: \`String\` is a reserved qualifier"
  judge_q() { judge_string "$W/$1"; }
  for bad in q_no_rows q_shipped q_generated q_half_lowered q_byte_rows q_first_cut_only \
             q_first_replaced_only q_not_reserved q_over_reserved q_no_collision q_no_path; do
    if [ -z "$(judge_q "$bad")" ]; then
      echo "  x SELF-TEST: '$bad' produced no complaint - the gate cannot see it"; fail=1
    else
      echo "  ok red on $bad"
    fi
  done
  if [ -n "$(judge_q q_good)" ]; then
    echo "  x SELF-TEST: the CORRECT qualifier form was rejected -"; judge_q q_good; fail=1
  else
    echo "  ok green on the correct qualifier form"
  fi

  ## judge_int. The five opinions are seen red over `String` above, so `Int`
  ## carries what is its own: master before F77, a row over another BIF, and
  ## the two other things a failed conversion could raise.
  I_CALLS="erlang:binary_to_integer/1 erlang:error/1 erlang:get_module_info/1 erlang:get_module_info/2"
  I_BARE="error: \`Int\` is a reserved qualifier, so no module may be called it"
  I_SHADOW="error: Go calls Int.FromString, and \`Int\` means two things here
  \`Int\` is a reserved qualifier — the compiler's own operations —
  and a \`using\` line also short-qualifies these to it:
    Shop.Text.Int.FromString(...)"
  I_CRASH='crashed: badarg "1x"'
  I_SECOND='(:error, "1x")'
  istub() {
    mkdir -p "$W/$1/Int"
    printf '%s' "$2" > "$W/$1/Int/value.out"; printf '%s' "$3" > "$W/$1/Int/calls.out"
    printf '%s' "$4" > "$W/$1/Int/bare.out";  printf '%s' "$5" > "$W/$1/Int/dotted.out"
    printf '%s' "$6" > "$W/$1/Int/shadow.out"; printf '%s' "$7" > "$W/$1/Int/crash.out"
    printf '%s' "${8-$I_SECOND}" > "$W/$1/Int/second.out"
  }
  #                     value  calls       bare       dotted  shadow       crash
  istub i_good          "42"   "$I_CALLS"  "$I_BARE"  "7"     "$I_SHADOW"  "$I_CRASH"
  ## Master before F77: `Int` was an unimported module.
  istub i_no_rows       "error: Int is called but never imported" "BEAM-UNREADABLE" \
                                           "1"        "7"     "7" \
                        "error: Int is called but never imported"
  ## The right value from another BIF of the same module: `erlang` is in every
  ## beam, so only the function tells this from the row.
  istub i_other_bif     "42"   "erlang:binary_to_list/1 erlang:error/1 erlang:get_module_info/1 erlang:get_module_info/2 erlang:list_to_integer/1" \
                                           "$I_BARE"  "7"     "$I_SHADOW"  "$I_CRASH"
  ## OTP's own `badarg` let through: it names nothing.
  istub i_bare_badarg   "42"   "$I_CALLS"  "$I_BARE"  "7"     "$I_SHADOW"  "crashed: error:badarg"
  ## The text raised alone, the answer ticket 123 did not take.
  istub i_text_alone    "42"   "$I_CALLS"  "$I_BARE"  "7"     "$I_SHADOW"  'crashed: error:<<"1x">>'
  ## Trunk before F81: the `?` did not parse after a dot.
  istub i_no_marker     "42"   "$I_CALLS"  "$I_BARE"  "7"     "$I_SHADOW"  "$I_CRASH" \
                        "error: syntax error before: '?'"
  ## The marker parsed and reached the plain form: a crash where the author
  ## asked for an answer.
  istub i_second_crashes "42"  "$I_CALLS"  "$I_BARE"  "7"     "$I_SHADOW"  "$I_CRASH" "$I_CRASH"
  ## The answer ticket 97 Q2 did not take: `option<int>`, the text thrown away.
  istub i_second_option "42"   "$I_CALLS"  "$I_BARE"  "7"     "$I_SHADOW"  "$I_CRASH" ":nothing"
  for bad in i_no_rows i_other_bif i_bare_badarg i_text_alone i_no_marker i_second_crashes i_second_option; do
    if [ -z "$(judge_int "$W/$bad")" ]; then
      echo "  x SELF-TEST: '$bad' produced no complaint - the gate cannot see it"; fail=1
    else
      echo "  ok red on $bad"
    fi
  done
  if [ -n "$(judge_int "$W/i_good")" ]; then
    echo "  x SELF-TEST: the CORRECT form of Int was rejected -"; judge_int "$W/i_good"; fail=1
  else
    echo "  ok green on the correct form of Int"
  fi

  ## judge_enum. As `Int`, `Enum` carries what is its own: master before F78,
  ## a sort that is not stable, a sort that ignores the key, and an argument
  ## of two kinds refused only as a list would refuse it.
  E_VALUE='[2, 6, 4, 5, 3, 1]'
  E_CALLS="erlang:get_module_info/1 erlang:get_module_info/2 lists:keysort/2"
  E_BARE="error: \`Enum\` is a reserved qualifier, so no module may be called it"
  E_SHADOW="error: Go calls Enum.SortBy, and \`Enum\` means two things here
  \`Enum\` is a reserved qualifier — the compiler's own operations —
  and a \`using\` line also short-qualifies these to it:
    Shop.Text.Enum.SortBy(...)"
  E_KINDS="error: Go hands Enum.SortBy a collection that may be a list or a map"
  E_INDEX='[("a", 0), ("b", 1)]'
  E_BOTH='[11, 5]'
  estub() {
    mkdir -p "$W/$1/Enum"
    printf '%s' "$2" > "$W/$1/Enum/value.out"; printf '%s' "$3" > "$W/$1/Enum/calls.out"
    printf '%s' "$4" > "$W/$1/Enum/bare.out";  printf '%s' "$5" > "$W/$1/Enum/dotted.out"
    printf '%s' "$6" > "$W/$1/Enum/shadow.out"; printf '%s' "$7" > "$W/$1/Enum/kinds.out"
    printf '%s' "${8-$E_INDEX}" > "$W/$1/Enum/index.out"
    printf '%s' "${9-$E_BOTH}" > "$W/$1/Enum/both.out"
  }
  #                     value       calls       bare       dotted  shadow       kinds        [index]  [both]
  estub e_good          "$E_VALUE"  "$E_CALLS"  "$E_BARE"  "7"     "$E_SHADOW"  "$E_KINDS"
  ## Master before F80: `Enum` had no operation of the name.
  estub e_no_index      "$E_VALUE"  "$E_CALLS"  "$E_BARE"  "7"     "$E_SHADOW"  "$E_KINDS" \
                        "error: Go calls Enum.WithIndex, and \`Enum\` has no operation of that name"
  ## `lists:enumerate/2` handed back as it comes: the place first.
  estub e_place_first   "$E_VALUE"  "$E_CALLS"  "$E_BARE"  "7"     "$E_SHADOW"  "$E_KINDS" \
                        '[(0, "a"), (1, "b")]'
  ## The count from 1, as `lists:enumerate/1` counts.
  estub e_from_one      "$E_VALUE"  "$E_CALLS"  "$E_BARE"  "7"     "$E_SHADOW"  "$E_KINDS" \
                        '[("a", 1), ("b", 2)]'
  ## Master before F82: `Enum` had no `Map`.
  estub e_no_map        "$E_VALUE"  "$E_CALLS"  "$E_BARE"  "7"     "$E_SHADOW"  "$E_KINDS"  "$E_INDEX" \
                        "error: Go calls Enum.Map, and \`Enum\` has no operation of that name"
  ## A list's row alone: the map is an argument the operation does not accept.
  estub e_map_list_only "$E_VALUE"  "$E_CALLS"  "$E_BARE"  "7"     "$E_SHADOW"  "$E_KINDS"  "$E_INDEX" \
                        "error: Go hands Enum.Map an argument it does not accept"
  ## The map's row answering a map with the same keys, which the outer call
  ## then has no list to take.
  estub e_map_a_map     "$E_VALUE"  "$E_CALLS"  "$E_BARE"  "7"     "$E_SHADOW"  "$E_KINDS"  "$E_INDEX" \
                        "error: Go returns a value its signature does not declare"
  ## Master before F78: `Enum` was an unimported module.
  estub e_no_rows       "error: Enum is called but never imported" "BEAM-UNREADABLE" \
                                                "1"        "7"     "7" \
                        "error: Enum is called but never imported"
  ## The keys compared with `<`: equal keys come back in another order.
  estub e_unstable      '[4, 6, 2, 1, 3, 5]' "$E_CALLS" "$E_BARE" "7" "$E_SHADOW" "$E_KINDS"
  ## The elements sorted and the key ignored: `lists:sort/1`.
  estub e_key_ignored   '[1, 2, 3, 4, 5, 6]' "erlang:get_module_info/1 erlang:get_module_info/2 lists:sort/1" \
                                                "$E_BARE"  "7"     "$E_SHADOW"  "$E_KINDS"
  ## Two kinds refused in the words for an argument that is no list, which
  ## name neither kind.
  estub e_kinds_unnamed "$E_VALUE"  "$E_CALLS"  "$E_BARE"  "7"     "$E_SHADOW" \
                        "error: Go hands Enum.SortBy an argument it does not accept"
  for bad in e_no_rows e_unstable e_key_ignored e_kinds_unnamed e_no_index e_place_first e_from_one \
             e_no_map e_map_list_only e_map_a_map; do
    if [ -z "$(judge_enum "$W/$bad")" ]; then
      echo "  x SELF-TEST: '$bad' produced no complaint - the gate cannot see it"; fail=1
    else
      echo "  ok red on $bad"
    fi
  done
  if [ -n "$(judge_enum "$W/e_good")" ]; then
    echo "  x SELF-TEST: the CORRECT form of Enum was rejected -"; judge_enum "$W/e_good"; fail=1
  else
    echo "  ok green on the correct form of Enum"
  fi

  ## judge_file. `File` carries what is its own: master before F79, the answer
  ## ticket 127 Q1 did not take, the bytes from another function, and four
  ## other things a failed read could raise.
  F_CALLS="erlang:error/1 erlang:get_module_info/1 erlang:get_module_info/2 file:read_file/1"
  F_BARE="error: \`File\` is a reserved qualifier, so no module may be called it"
  F_SHADOW="error: Go calls File.Read, and \`File\` means two things here
  \`File\` is a reserved qualifier — the compiler's own operations —
  and a \`using\` line also short-qualifies these to it:
    Shop.Text.File.Read(...)"
  F_CRASH='crashed: enoent "/no/such/file.txt"'
  fstub() {
    mkdir -p "$W/$1/File"
    printf '%s' "$2" > "$W/$1/File/value.out"; printf '%s' "$3" > "$W/$1/File/calls.out"
    printf '%s' "$4" > "$W/$1/File/bare.out";  printf '%s' "$5" > "$W/$1/File/dotted.out"
    printf '%s' "$6" > "$W/$1/File/shadow.out"; printf '%s' "$7" > "$W/$1/File/crash.out"
  }
  #                     value      calls       bare       dotted  shadow       crash
  fstub f_good          '"hello"'  "$F_CALLS"  "$F_BARE"  "7"     "$F_SHADOW"  "$F_CRASH"
  ## Master before F79: `File` was an unimported module.
  fstub f_no_rows       "error: File is called but never imported" "BEAM-UNREADABLE" \
                                               "1"        "7"     "7" \
                        "error: File is called but never imported"
  ## TICKET 127 Q1's OTHER ANSWER: a `File` written in B# and shipped. The
  ## bytes and the crash are right, and only the import chunk can see it.
  fstub f_shipped       '"hello"'  "File:Read/1 erlang:get_module_info/1 erlang:get_module_info/2" \
                                               "$F_BARE"  "7"     "$F_SHADOW"  "$F_CRASH"
  ## The right bytes from another function: `prim_file` is what `file` calls.
  fstub f_other_function '"hello"' "erlang:error/1 erlang:get_module_info/1 erlang:get_module_info/2 prim_file:read_file/1" \
                                               "$F_BARE"  "7"     "$F_SHADOW"  "$F_CRASH"
  ## `{ok, Bytes}` matched and nothing else: OTP's reason, and no path.
  fstub f_badmatch      '"hello"'  "erlang:get_module_info/1 erlang:get_module_info/2 file:read_file/1" \
                                               "$F_BARE"  "7"     "$F_SHADOW"  "crashed: badmatch (:error, :enoent)"
  ## The reason raised alone.
  fstub f_reason_alone  '"hello"'  "$F_CALLS"  "$F_BARE"  "7"     "$F_SHADOW"  "crashed: error:enoent"
  ## A tag of B#'s own in front, the answer ticket 127 Q2 did not take.
  fstub f_own_tag       '"hello"'  "$F_CALLS"  "$F_BARE"  "7"     "$F_SHADOW" \
                        'crashed: error:{file_not_read,<<"/no/such/file.txt">>,enoent}'
  ## The pair the other way round: the path first is no tag `bsc` prints.
  fstub f_path_first    '"hello"'  "$F_CALLS"  "$F_BARE"  "7"     "$F_SHADOW" \
                        'crashed: error:{<<"/no/such/file.txt">>,enoent}'
  for bad in f_no_rows f_shipped f_other_function f_badmatch f_reason_alone f_own_tag f_path_first; do
    if [ -z "$(judge_file "$W/$bad")" ]; then
      echo "  x SELF-TEST: '$bad' produced no complaint - the gate cannot see it"; fail=1
    else
      echo "  ok red on $bad"
    fi
  done
  if [ -n "$(judge_file "$W/f_good")" ]; then
    echo "  x SELF-TEST: the CORRECT form of File was rejected -"; judge_file "$W/f_good"; fail=1
  else
    echo "  ok green on the correct form of File"
  fi

  ## judge_set. `Set` carries what is its own: master before F83, a `Set`
  ## written in B# and shipped, a `Has` that always answers, one that hands
  ## OTP its arguments in B#'s order, a set named as the map it is, and
  ## F84's rows: a `Union` that keeps only its left set, a `Size` that is not
  ## the count the set holds, and a `ToList` that drops an element.
  S_VALUE='([:true, :false], 3, ["a", "b", "c"])'
  S_CALLS="erlang:get_module_info/1 erlang:get_module_info/2 lists:sort/1 maps:from_keys/2 maps:keys/1 maps:merge/2"
  S_BARE="error: \`Set\` is a reserved qualifier, so no module may be called it"
  S_SHADOW="error: Go calls Set.Has, and \`Set\` means two things here
  \`Set\` is a reserved qualifier — the compiler's own operations —
  and a \`using\` line also short-qualifies these to it:
    Shop.Text.Set.Has(...)"
  S_NAMED="error: Go returns a value its signature does not declare
  not covered by the declared return type:
    set<string>"
  sstub() {
    mkdir -p "$W/$1/Set"
    printf '%s' "$2" > "$W/$1/Set/value.out"; printf '%s' "$3" > "$W/$1/Set/calls.out"
    printf '%s' "$4" > "$W/$1/Set/bare.out";  printf '%s' "$5" > "$W/$1/Set/dotted.out"
    printf '%s' "$6" > "$W/$1/Set/shadow.out"; printf '%s' "$7" > "$W/$1/Set/named.out"
  }
  #                     value       calls       bare       dotted  shadow       named
  sstub s_good          "$S_VALUE"  "$S_CALLS"  "$S_BARE"  "7"     "$S_SHADOW"  "$S_NAMED"
  ## Master before F83: `Set` was an unimported module and `set` no type.
  sstub s_no_rows       "error: Set is called but never imported" "BEAM-UNREADABLE" \
                                                "1"        "7"     "7" \
                        "error: Set is called but never imported"
  ## A set asked through `sets`: the same answer, and a spec Dialyzer refuses.
  sstub s_through_sets  "$S_VALUE"  "$S_CALLS sets:is_element/2" \
                                                "$S_BARE"  "7"     "$S_SHADOW"  "$S_NAMED"
  ## A `Set` written in B# and shipped, which ticket 96 Q6's terms rule out.
  sstub s_shipped       "$S_VALUE"  "Set:FromList/1 Set:Has/2 Set:Size/1 Set:ToList/1 Set:Union/2 erlang:get_module_info/1 erlang:get_module_info/2" \
                                                "$S_BARE"  "7"     "$S_SHADOW"  "$S_NAMED"
  ## `Has` answering for anything.
  sstub s_has_always    '([:true, :true], 3, ["a", "b", "c"])' "$S_CALLS" "$S_BARE" "7"  "$S_SHADOW"  "$S_NAMED"
  ## OTP handed the set first: `maps:is_key/2` takes the key first.
  sstub s_unswapped     'crashed: error:{badmap,<<"b">>}' "$S_CALLS" "$S_BARE" "7" "$S_SHADOW" "$S_NAMED"
  ## The type named as the map it is, which no author wrote.
  sstub s_named_a_map   "$S_VALUE"  "$S_CALLS"  "$S_BARE"  "7"     "$S_SHADOW" \
                        "error: Go returns a value its signature does not declare
  not covered by the declared return type:
    map<string, []>"
  ## `Union` answering its left set: `c` is lost and the count is two.
  sstub s_union_left    '([:true, :false], 2, ["a", "b"])' "$S_CALLS" "$S_BARE" "7" "$S_SHADOW" "$S_NAMED"
  ## `Size` answering a count other than what the set holds: here the two
  ## lists' lengths added, so the shared `b` counts twice.
  sstub s_size_with_dups '([:true, :false], 4, ["a", "b", "c"])' "$S_CALLS" "$S_BARE" "7" "$S_SHADOW" "$S_NAMED"
  ## `ToList` losing an element the set holds.
  sstub s_to_list_short '([:true, :false], 3, ["a", "b"])' "$S_CALLS" "$S_BARE" "7" "$S_SHADOW" "$S_NAMED"
  for bad in s_no_rows s_through_sets s_shipped s_has_always s_unswapped s_named_a_map \
             s_union_left s_size_with_dups s_to_list_short; do
    if [ -z "$(judge_set "$W/$bad")" ]; then
      echo "  x SELF-TEST: '$bad' produced no complaint - the gate cannot see it"; fail=1
    else
      echo "  ok red on $bad"
    fi
  done
  if [ -n "$(judge_set "$W/s_good")" ]; then
    echo "  x SELF-TEST: the CORRECT form of Set was rejected -"; judge_set "$W/s_good"; fail=1
  else
    echo "  ok green on the correct form of Set"
  fi

  ## judge_heap. `Heap` carries what is its own: master before F90, a `Heap`
  ## written in B# and shipped, an `apply` the compiler could not fold, a heap
  ## ordered by element, one that keeps an entry put twice, a heap named as
  ## the tuple it is, a plain `Pop` that answers for nothing, and a `?Pop`
  ## that crashes.
  H_VALUE='([("b", 1), ("c", 1), ("a", 3)], :nothing)'
  H_CALLS="erlang:get_module_info/1 erlang:get_module_info/2 gb_sets:add_element/2 gb_sets:from_list/1 gb_sets:is_empty/1 gb_sets:take_smallest/1"
  H_BARE="error: \`Heap\` is a reserved qualifier, so no module may be called it"
  H_SHADOW="error: Go calls Heap.Put, and \`Heap\` means two things here
  \`Heap\` is a reserved qualifier — the compiler's own operations —
  and a \`using\` line also short-qualifies these to it:
    Shop.Text.Heap.Put(...)"
  H_NAMED="error: Go returns a value its signature does not declare
  not covered by the declared return type:
    heap<string, int>"
  H_CRASH="crashed: error:function_clause"
  hstub() {
    mkdir -p "$W/$1/Heap"
    printf '%s' "$2" > "$W/$1/Heap/value.out"; printf '%s' "$3" > "$W/$1/Heap/calls.out"
    printf '%s' "$4" > "$W/$1/Heap/bare.out";  printf '%s' "$5" > "$W/$1/Heap/dotted.out"
    printf '%s' "$6" > "$W/$1/Heap/shadow.out"; printf '%s' "$7" > "$W/$1/Heap/named.out"
    printf '%s' "$8" > "$W/$1/Heap/crash.out"
  }
  #                     value       calls       bare       dotted  shadow       named       crash
  hstub h_good          "$H_VALUE"  "$H_CALLS"  "$H_BARE"  "7"     "$H_SHADOW"  "$H_NAMED"  "$H_CRASH"
  ## Master before F90: `Heap` was an unimported module and `heap` no type.
  hstub h_no_rows       "error: Heap is called but never imported" "BEAM-UNREADABLE" \
                                                "1"        "7"     "7" \
                        "error: unknown type heap" "error: unknown type heap"
  ## A `Heap` written in B# and shipped, which ticket 96 Q6's terms rule out.
  hstub h_shipped       "$H_VALUE"  "Heap:FromList/1 Heap:Put/3 Heap:Pop/1 erlang:get_module_info/1 erlang:get_module_info/2" \
                                                "$H_BARE"  "7"     "$H_SHADOW"  "$H_NAMED"  "$H_CRASH"
  ## `apply` handed a module held in a variable, which erlc cannot fold.
  hstub h_apply_unfolded "$H_VALUE" "$H_CALLS erlang:apply/3" \
                                                "$H_BARE"  "7"     "$H_SHADOW"  "$H_NAMED"  "$H_CRASH"
  ## The pair handed to `gb_sets` element first: ordered by element, not priority.
  hstub h_by_element    '([("a", 3), ("b", 1), ("c", 1)], :nothing)' "$H_CALLS" "$H_BARE" "7" "$H_SHADOW" "$H_NAMED" "$H_CRASH"
  ## A heap of its own that keeps an entry put twice (ticket 142 Q3 keeps one).
  hstub h_keeps_dups    '([("b", 1), ("c", 1), ("a", 3), ("a", 3)], :nothing)' "$H_CALLS" "$H_BARE" "7" "$H_SHADOW" "$H_NAMED" "$H_CRASH"
  ## The type named as the tuple it is, with the tree's hidden name showing.
  hstub h_named_a_tuple "$H_VALUE"  "$H_CALLS"  "$H_BARE"  "7"     "$H_SHADOW" \
                        "error: Go returns a value its signature does not declare
  not covered by the declared return type:
    (int, heap\$tree\$41)"  "$H_CRASH"
  ## The plain form answering `:nothing`, the silent-absent read 48 Q8 refused.
  hstub h_pop_answers   "$H_VALUE"  "$H_CALLS"  "$H_BARE"  "7"     "$H_SHADOW"  "$H_NAMED"  ":nothing"
  ## The marked form crashing where it must answer.
  hstub h_marked_crashes 'crashed: error:function_clause' "$H_CALLS" "$H_BARE" "7" "$H_SHADOW" "$H_NAMED" "$H_CRASH"
  for bad in h_no_rows h_shipped h_apply_unfolded h_by_element h_keeps_dups \
             h_named_a_tuple h_pop_answers h_marked_crashes; do
    if [ -z "$(judge_heap "$W/$bad")" ]; then
      echo "  x SELF-TEST: '$bad' produced no complaint - the gate cannot see it"; fail=1
    else
      echo "  ok red on $bad"
    fi
  done
  if [ -n "$(judge_heap "$W/h_good")" ]; then
    echo "  x SELF-TEST: the CORRECT form of Heap was rejected -"; judge_heap "$W/h_good"; fail=1
  else
    echo "  ok green on the correct form of Heap"
  fi

  [ "$fail" -eq 0 ] || { echo "self-test FAILED"; exit 1; }
  echo "self-test passed: eighty-four defects seen, all seven correct forms accepted"
  exit 0
fi

[ -x "$BSC" ] || { echo "no built bsc at $BSC - run rebar3 escriptize"; exit 2; }
W="$(mktemp -d)"; trap 'rm -rf "$W"' EXIT
probe "$W"
probe_added "$W"
out="$(judge "$W"; judge_added "$W")"
if [ -n "$out" ]; then echo "$out"; exit 1; fi
echo "  ok         List/Term/Map/Float/String/Int/Enum/File/Set/Heap are reserved qualifiers, lowered to OTP at the site or through a function written into the module, and refused when shadowed; Map's rows lower to maps, String's to string, Map.Get crashes on a missing key and Map.?Get answers, List.First and List.Last crash on [] and their ? forms answer :nothing, Int.FromString raises (:badarg, text) and Int.?FromString answers (:error, text), Enum.SortBy is stable and refuses a list-or-map argument, Enum.WithIndex gives the item then its place from 0, Enum.Max, Min, MaxBy, MinBy, Find and At crash where nothing answers and their ? forms answer :nothing while List.Max is refused, Enum.Map over a map answers a list, File.Read raises (reason, path), Set.FromList, Set.Has, Set.Size, Set.ToList and Set.Union operate on the map OTP's sets builds, through maps, over a type named set<T>, and Heap.FromList, Heap.Put and the Heap.Pop pair operate on the tuple OTP's gb_sets builds, smallest priority first, over a type named heap<E, P>"
