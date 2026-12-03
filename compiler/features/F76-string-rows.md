# F76 — `String.Split`, over OTP's `string`

**Status**      **built 2026-12-03**, not closed — 16 tests in `string_rows_tests`, 14 red on
                master and two controls green before and after;
                `check-reserved-qualifiers.sh` gained the per-qualifier probes, seen red on
                master for four reasons, nine red stubs and one green beside them
**Implements**  [ticket 96](../../wayfinder/issues/96-standard-environment-breadth.md) Q1 (a row
                is OTP's own function), Q2 (Elixir's names) and Q6 (the qualifier is
                reserved). Decides nothing: the one row that needed a decision was held back
                and raised as [ticket 122](../../wayfinder/issues/122-string-replace-every-occurrence.md)
**Closes**      [ENG-455](https://linear.app/davewil/issue/ENG-455) **in part**: one row of
                thirteen, and the reservation
**Depends on**  F75 (a row's signature as B# source, a constant in a row's order), F62 (the
                row table), F32 (the reservation and its three refusals)
**Leaves**      `Replace`, which waits on ticket 122. The other eleven rows ENG-455 names:
                `Length`, `Join`, `Trim`, `ToUpper`, `ToLower`, `StartsWith`, `EndsWith`,
                `Contains`, `Slice`, `Reverse` and `Pad`. Each of the twelve is refused today as
                an operation `String` does not have. The conversions (`String.FromInt` and the
                rest) are [ENG-462](https://linear.app/davewil/issue/ENG-462)'s

## Why this one now

David's rule for the Advent of Code 2026 programs (2026-12-02) is to fill a gap when a program
needs it, not by default. The build's brief named two `String` rows those programs asked for,
`Split` and `Replace`. At `1cca8c3` each call was refused with *"String is called but never
imported: add `using String`"*, advice that could not work. `Split` is built here. `Replace` is
not: see *Held back*. No other `String` row has been asked for, so none is built.

## The program

```csharp
module Fields

public list<string> Of(string line)
Of(line) -> String.Split(line, ",")

public int Count(string line)
Count(line) -> line |> String.Split(",") |> List.Length()
```

`Of` compiles to `string:split(Line, <<",">>, all)`. No `String.beam` ships and no `using` line
is written. The program is `examples/Fields/`.

## The rule

- **One row, declared as B# source** in `bs_check:declared_rows/0`: `{'String', 'Split', 2}`,
  over `string:split/3`, with the order `[1, 2, {atom, all}]` and the signature
  `list<string> Split(string s, string separator)`.
- **`Split` cuts at every separator.** Ticket 96 Q1 wrote the call out: *"`String.Split` as
  `string:split(S, P, all)`"*. `all` is the row's constant third argument (F75's `{atom, A}`
  order entry).
- **The row takes and returns `string`, never `binary`** (ENG-455). A `binary` argument is
  refused at the call as an argument the row does not accept.
- **Looking for `e` does not find an `e` that carries a combining accent.** `string:split/3` is
  not a byte search, so `String.Split` of `x`, `e`, U+0301, `y` at `"e"` is one piece. Elixir's
  `String.split` gives two (measured, Elixir 1.20.4). Ticket 96 Q1 chose the OTP function, so
  the behaviour is OTP's. This one case is all the documents claim; see *Findings* for where
  the rule stops.
- **`String` is reserved on the terms `List` took** (ticket 96 Q6, ticket 67 Q6). It joined
  `bs_check:reserved_qualifiers/0`, and nothing else changed: `module String` is refused,
  `module Shop.Text.String` compiles, and under `using Shop.Text` a call written
  `String.Split(...)` is refused as meaning two things, with `Shop.Text.String.Split(...)`
  printed as what to write. An operation `String` lacks is refused by name, never as a missing
  import.

## Held back: `String.Replace`

ENG-455 gives the row as `string:replace/4`. That function's fourth argument says which
occurrences are replaced, `leading`, `trailing` or `all`, and it has no default. No ticket says
which one `String.Replace` is. The first build of this feature, `f6b105f`, took `all` and called
it a reading of the issue; both reviews of that commit called it a decision. The row came out
again and the question is [ticket 122](../../wayfinder/issues/122-string-replace-every-occurrence.md).

The ticket also records that either answer needs a `generated` row. `string:replace/4` answers
the pieces around each replacement as a list, and ENG-455 has every `String` row return a
`string`, so something has to join them.

## The gate

`check-reserved-qualifiers.sh` had eight probes written around `List` and `Map`. A qualifier
added since is judged by one function, `judge_qualifier`, over five outputs: the row's value,
the beam's imports, `module <Q>`, `module Shop.Text.<Q>`, and the shadowed call. `String` is one
call to it, and the next qualifier is one more.

The imports are read as `module:function/arity`. A check on the module alone would pass a row
over `binary:split/3`, which answers the same on ASCII, and would say nothing at all about a row
over a BIF, since `erlang` is in every beam. The self-test's `q_byte_rows` stub is that
program.

The value is held by its own stub, `q_first_cut_only`: the row lowered with `leading`, which
imports the same `string:split/3` and answers `["a", "b,c"]`. With the value check deleted from
`judge_qualifier`, the self-test fails on that stub and no other.

## Findings

- **Printing a string with a character above U+00FF crashes `bsc`**
  ([ENG-610](https://linear.app/davewil/issue/ENG-610)). `bsc P Go` on a function returning
  `"a → b"` dies in `bsc:report_run/1`, whose `io:format("~s~n", ...)` needs `~ts`. It is on
  master before this feature and is not fixed here. The tests print `é` and `ï`, which are below
  the line, and count the pieces where they need a combining accent.
- **A separator is found inside a grapheme cluster when the match ends where the cluster
  does.** Measured on OTP 28: `x`, `e`, U+0301, `y` split at U+0301 alone is two pieces, `"xe"`
  and `"y"`. `"a\r\nb"` split at `"\n"` is two pieces and at `"\r"` is one. So *"by grapheme
  cluster"* is not the rule, and LANGUAGE.md does not say it. No test pins these three.
- **An empty separator matches nowhere.** `String.Split("abc", "")` is `["abc"]`, which is what
  `string:split/3` does. Elixir's `String.split("abc", "")` is `["", "a", "b", "c", ""]`
  (measured, Elixir 1.20.4). No ticket reaches this, so OTP's stands, as F75 left
  `List.Seq(5, 1)`. No test pins it and LANGUAGE.md does not promise it.
- **The residual of a wrong return is `[string, ..]`.** `String.Split` returned as `list<int>`
  is refused naming a list with at least one string in it, because the empty list is a
  `list<int>` as well.

## Left

- **`Replace`**, on ticket 122.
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
| F76.2 | `String.Split("café;naïve", ";")`; `String.Split("1é2é3", "é")` | `["café", "naïve"]`; `["1", "2", "3"]` |
| F76.3 | the number of pieces of `String.Split` of `x`, `e` with a combining accent, `y`, at `"e"` | `1` |
| F76.4 | `String.Split` returned as `list<string>`; as `list<int>`; a `binary` as its text; as its separator | compiles; refused, naming `[string, ..]`; refused as argument 1 the row does not accept; as argument 2 |
| F76.5 | `s \|> String.Split(",")` | as the direct call |
| F76.6 | a program calling the row | its import chunk holds `string:split/3` and no capitalised module; no `String.beam` is written |
| F76.7 | `module String`; `module Shop.Text.String` with its own `Split` | refused: *"`String` is a reserved qualifier"*; compiles and runs |
| F76.8 | `String.Split(s, ",")` under `using Shop.Text`; `Shop.Text.String.Split(s, ",")` in full | refused: *"`String` means two things here"*, printing `Shop.Text.String.Split(`; runs the user's function |
| F76.9 | `String.Frobnicate(s)`; `String.Split(s)` | *"`String` has no operation of that name"*, with no import advice; *"`String.Split` takes 2 arguments"* |
