# F76 — `String.Split` and `String.Replace`, over OTP's `string`

**Status**      **built 2026-12-03**, not closed — 24 tests in `string_rows_tests`. `Split`
                came first: 16 tests, 14 red on master and two controls green before and
                after. `Replace` followed the same day, once ticket 122 was answered: nine
                tests red on `5011d33` and fifteen green beside them.
                `check-reserved-qualifiers.sh` gained the per-qualifier probes, seen red on
                master for four reasons and on `5011d33` for two; its self-test holds
                eleven red cases over `String` and one green beside them
**Implements**  [ticket 96](../../wayfinder/issues/96-standard-environment-breadth.md) Q1 (a row
                is OTP's own function), Q2 (Elixir's names) and Q6 (the qualifier is
                reserved), and
                [ticket 122](../../wayfinder/issues/122-string-replace-every-occurrence.md)
                (`Replace` replaces every occurrence). Decides nothing: the one row that
                needed a decision was held back until the ticket was answered
**Closes**      [ENG-455](https://linear.app/davewil/issue/ENG-455) **in part**: two rows of
                thirteen, and the reservation
**Depends on**  F75 (a row's signature as B# source, a constant in a row's order, a
                `generated` row written from Erlang text), F62 (the row table), F32 (the
                reservation and its three refusals)
**Leaves**      the other eleven rows ENG-455 names: `Length`, `Join`, `Trim`, `ToUpper`,
                `ToLower`, `StartsWith`, `EndsWith`, `Contains`, `Slice`, `Reverse` and `Pad`.
                Each is refused today as an operation `String` does not have. The conversions
                (`String.FromInt` and the rest) are
                [ENG-462](https://linear.app/davewil/issue/ENG-462)'s

## Why this one now

David's rule for the Advent of Code 2026 programs (2026-12-02) is to fill a gap when a program
needs it, not by default. The build's brief named two `String` rows those programs asked for,
`Split` and `Replace`. At `1cca8c3` each call was refused with *"String is called but never
imported: add `using String`"*, advice that could not work. Both are built here. No other
`String` row has been asked for, so none is built.

## The program

```csharp
module Fields

public list<string> Of(string line)
Of(line) -> String.Split(line, ",")

public int Count(string line)
Count(line) -> line |> String.Split(",") |> List.Length()

public list<string> OfMixed(string line)
OfMixed(line) -> line |> String.Replace(";", ",") |> String.Split(",")
```

`Of` compiles to `string:split(Line, <<",">>, all)`. `OfMixed` calls `'bs@String@Replace@3'`, a
function written into the module, whose body is
`unicode:characters_to_binary(string:replace(S, Pattern, Replacement, all))`. No `String.beam`
ships and no `using` line is written. The program is `examples/Fields/`, and
`bsc Fields OfMixed '"a;b;c,d"'` prints `["a", "b", "c", "d"]`.

## The rule

- **Two rows, both declared as B# source** in `bs_check:declared_rows/0`:

  | Row | Target | Signature |
  |---|---|---|
  | `String.Split/2` | `string:split/3`, with the order `[1, 2, {atom, all}]` | `list<string> Split(string s, string separator)` |
  | `String.Replace/3` | `generated`, over `string:replace/4` with `all` | `string Replace(string s, string pattern, string replacement)` |

- **`Split` cuts at every separator.** Ticket 96 Q1 wrote the call out: *"`String.Split` as
  `string:split(S, P, all)`"*. `all` is the row's constant third argument (F75's `{atom, A}`
  order entry).
- **`Replace` replaces every occurrence of the pattern.** Ticket 122 decided it:
  `string:replace(S, Pattern, Replacement, all)`. `"a-b-c"` with `-` replaced by `+` is
  `"a+b+c"`, and replacing with `""` deletes.
- **`Replace` is a `generated` row because `string:replace/4` does not answer a string.** It
  returns the pieces around each replacement as a list, `["a", "+", "b", "+", "c"]`. ENG-455
  has every `String` row return a `string`, so the row is a local function that joins them,
  written into the module that calls it as `List.Insert` is. Ticket 122's round stated this
  cost and did not ask it. See *Findings* for the join.
- **Every argument is a `string` and never a `binary`, and so is what comes back** (ENG-455):
  `Split` answers a `list<string>` and `Replace` one `string`. A `binary` is refused at the call,
  in any position, as an argument the row does not accept. The tests hand each position a
  `binary` in turn, because a `string` is accepted where a `binary` is declared (F74): a row
  signed with `binary` passes every test that only hands it text.
- **Looking for `e` does not find an `e` that carries a combining accent.** Neither OTP function
  is a byte search, so `String.Split` of `x`, `e`, U+0301, `y` at `"e"` is one piece and
  `String.Replace` of it from `"e"` to `"o"` is the text unchanged. Elixir's `String.split`
  gives two pieces and its `String.replace` changes the letter (measured, Elixir 1.20.4).
  Ticket 96 Q1 chose the OTP function, so the behaviour is OTP's. This one case is all the
  documents claim; see *Findings* for where the rule stops.
- **`String` is reserved on the terms `List` took** (ticket 96 Q6, ticket 67 Q6). It joined
  `bs_check:reserved_qualifiers/0`, and nothing else changed: `module String` is refused,
  `module Shop.Text.String` compiles, and under `using Shop.Text` a call written
  `String.Split(...)` is refused as meaning two things, with `Shop.Text.String.Split(...)`
  printed as what to write. An operation `String` lacks is refused by name, never as a missing
  import.

## `String.Replace` was held back, and why

ENG-455 gives the row as `string:replace/4`. That function's fourth argument says which
occurrences are replaced, `leading`, `trailing` or `all`, and it has no default. No ticket said
which one `String.Replace` is. The first build of this feature, `f6b105f`, took `all` and called
it a reading of the issue; both reviews of that commit called it a decision. The row came out
again and the question was [ticket 122](../../wayfinder/issues/122-string-replace-every-occurrence.md),
answered 2026-12-03: every occurrence. The row went back in the same day, with its tests
brought to `Split`'s standard: non-ASCII answers are compared inside the program, and the
accented-letter test claims one case and no rule.

## The gate

`check-reserved-qualifiers.sh` had eight probes written around `List` and `Map`. A qualifier
added since is judged by one function, `judge_qualifier`, over five outputs: the row's value,
the beam's imports, `module <Q>`, `module Shop.Text.<Q>`, and the shadowed call. `String` is one
call to it, and the next qualifier is one more.

The imports are read as `module:function/arity`. A check on the module alone would pass a row
over `binary:split/3`, which answers the same on ASCII, and would say nothing at all about a row
over a BIF, since `erlang` is in every beam. The self-test's `q_byte_rows` stub is that
program.

The probe calls both rows, `String.Split(String.Replace(s, ";", ","), ",")`, over `"a;b;c,d"`.
The text holds two `;` and one `,` so that each row's `all` shows in the value. Two stubs hold
the value check: `q_first_cut_only` is `Split` lowered with `leading`, answering
`["a", "b,c,d"]`, and `q_first_replaced_only` is `Replace` lowered with `leading`, answering
`["a", "b;c", "d"]`. Each imports exactly what the correct form imports. With the value check
deleted from `judge_qualifier`, the self-test fails on those two stubs and no other (run
2026-12-03). The second is not a made-up answer: with `leading` written into the row, the real
gate printed it.

`q_half_lowered` is one row lowered and the other not: every function the judge is given is
wanted, not the first alone.

## Findings

- **Printing a string with a character above U+00FF crashes `bsc`**
  ([ENG-610](https://linear.app/davewil/issue/ENG-610)). `bsc P Go` on a function returning
  `"a → b"` dies in `bsc:report_run/1`, whose `io:format("~s~n", ...)` needs `~ts`. It is on
  master before this feature and is not fixed here. The same line prints `é` as the byte `e9`
  when no locale is set and as UTF-8 under `en_US.UTF-8` (measured), so the tests print no
  character above ASCII: they compare non-ASCII pieces inside the program and count them where
  they need a combining accent.
- **Where `string:split/3` finds a separator is not *"by grapheme cluster"*, and no rule is
  claimed here.** Three measurements, OTP 28: `x`, `e`, U+0301, `y` split at U+0301 alone is
  two pieces, `"xe"` and `"y"`; `"a\r\nb"` split at `"\n"` is two pieces; split at `"\r"` it
  is one. LANGUAGE.md says only what F76.3 pins. No test pins these three.
- **`string:replace/4` finds its pattern where `string:split/3` finds its separator.** The same
  three inputs, OTP 28: U+0301 alone is replaced, leaving `"xe"`, the replacement and `"y"`;
  `"\n"` in `"a\r\nb"` is replaced; `"\r"` in it is not. No test pins these either.
- **An empty separator matches nowhere, and so does an empty pattern.** `String.Split("abc", "")`
  is `["abc"]` and `String.Replace("abc", "", "x")` is `"abc"`, which is what OTP's functions
  do. Elixir's `String.split("abc", "")` is `["", "a", "b", "c", ""]` and its
  `String.replace("abc", "", "x")` is `"xaxbxcx"` (measured, Elixir 1.20.4). No ticket reaches
  this, so OTP's stands, as F75 left `List.Seq(5, 1)`. No test pins it and LANGUAGE.md does
  not promise it.
- **The join is `unicode:characters_to_binary/1`, and no `string` tells it from another.** It is
  the function ticket 122's round named. Over binaries, `string:replace/4` answers binaries
  only (measured, including non-ASCII text), so `iolist_to_binary/1` joins every `string` to
  the same bytes. The two part only on bytes that are not UTF-8, which no `string` holds: the
  first answers OTP's error triple and the second the bytes. The one way seen to reach that is
  a call from outside B#, such as the CLI's, because a `string` parameter has no test at the
  boundary: `bsc P Go '<<97,45,255,45,98>>'` over `String.Replace(s, "-", "+")` prints
  `(:error, "a+", [<<"ÿ">>, "+", "b"])`. That is on record and is not this feature's: the
  `binary` kind test is owed ([F24](F24-boundary-kind.md) §5), and it would not stop these
  bytes, since [ticket 49](../../wayfinder/issues/49-what-the-valve-keys-on.md) measured that
  `binary \ string` has no BEAM guard. No test pins it and nothing promises it.
- **The residual of a wrong return is `[string, ..]`.** `String.Split` returned as `list<int>`
  is refused naming a list with at least one string in it, because the empty list is a
  `list<int>` as well.

## Left

- **The other eleven rows**, each one line in `declared_rows/0` once a program needs it.
  `Length` counts grapheme clusters (ENG-455). `Join` is under both `List` and `String` in
  ticket 96's roster, and `Pad`'s arguments are not written down anywhere; both want a look at
  the tickets before a build.
- **The `bsc` crash on a wide character**, ENG-610. It will be met by the first program that
  prints text it has split.

## Scenarios

| Id | Given | Then |
|---|---|---|
| F76.1 | `String.Split(s, ",")` of `"a,b,,c"`; of `"abc"`; of `""`; `String.Split("a, b", ", ")` | `["a", "b", "", "c"]`; `["abc"]`; `[""]`; `["a", "b"]` |
| F76.2 | `String.Split("café;naïve", ";") == ["café", "naïve"]`; the same against `["caf", "naïve"]`; `String.Split("1é2é3", "é")` | `:true`; `:false`; `["1", "2", "3"]` |
| F76.3 | the number of pieces of `String.Split` of `x`, `e` with a combining accent, `y`, at `"e"` | `1` |
| F76.4 | `String.Split` returned as `list<string>`; as `list<int>`; a `binary` as its text; as its separator | compiles; refused, naming `[string, ..]`; refused as argument 1 the row does not accept; as argument 2 |
| F76.5 | `s \|> String.Split(",")` | as the direct call |
| F76.6 | `String.Replace(s, "-", "+")` of `"a-b-c"`; of `"a--b"`; of `"abc"`; of `""`; `String.Replace(s, "-", "")` of `"a-b-c"` | `"a+b+c"`; `"a++b"`; `"abc"`; `""`; `"abc"` |
| F76.7 | `String.Replace("naïve café", "é", "è") == "naïve cafè"`; the same against `"naïve café"` | `:true`; `:false` |
| F76.8 | `String.Replace` of `x`, `e` with a combining accent, `y`, from `"e"` to `"o"`, compared with the text it was given | `:true` |
| F76.9 | `String.Replace` returned as `string`; as `int`; its answer handed to `String.Split`; a `binary` as its text, as its pattern, as its replacement; `s \|> String.Replace("-", "+")` | compiles; refused: *"returns a value its signature does not declare"*; `["a", "b", "c"]`; each refused once, as argument 1 the row does not accept, as argument 2, as argument 3; as the direct call |
| F76.10 | one program calling both rows | its import chunk holds `string:split/3` and `string:replace/4` and no capitalised module; no `String.beam` is written |
| F76.11 | `module String`; `module Shop.Text.String` with its own `Split` | refused: *"`String` is a reserved qualifier"*; compiles and runs |
| F76.12 | `String.Split(s, ",")` under `using Shop.Text`; `Shop.Text.String.Split(s, ",")` in full | refused: *"`String` means two things here"*, printing `Shop.Text.String.Split(`; runs the user's function |
| F76.13 | `String.Frobnicate(s)`; `String.Split(s)` | *"`String` has no operation of that name"*, with no import advice; *"`String.Split` takes 2 arguments"* |
