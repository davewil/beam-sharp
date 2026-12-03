# F76 — `String.Split` and `String.Replace`, over OTP's `string`

**Status**      **built 2026-12-03**, not closed — 24 tests in `string_rows_tests`, 22 red on
                master and two controls green before and after;
                `check-reserved-qualifiers.sh` gained the per-qualifier probes, seen red on
                master for four reasons, nine red stubs and one green beside them
**Implements**  [ticket 96](../../wayfinder/issues/96-standard-environment-breadth.md) Q1 (a row
                is OTP's own function), Q2 (Elixir's names) and Q6 (the qualifier is
                reserved). Decides nothing
**Closes**      [ENG-455](https://linear.app/davewil/issue/ENG-455) **in part**: two rows of
                thirteen, and the reservation
**Depends on**  F75 (a row's signature as B# source, a constant in a row's order, a
                `generated` row written from Erlang text), F62 (the row table), F32 (the
                reservation and its three refusals)
**Leaves**      the other eleven rows ENG-455 names: `Length`, `Join`, `Trim`, `ToUpper`,
                `ToLower`, `StartsWith`, `EndsWith`, `Contains`, `Slice`, `Reverse` and `Pad`.
                Each is refused today as an operation `String` does not have. The conversions
                (`String.FromInt` and the rest) are [ENG-462](https://linear.app/davewil/issue/ENG-462)'s

## Why this one now

David's rule for the Advent of Code 2026 programs (2026-12-02) is to fill a gap when a program
needs it, not by default. `String.Split` and `String.Replace` are the two `String` rows those
programs asked for. At `1cca8c3` each call was refused with *"String is called but never
imported: add `using String`"*, advice that could not work. No other `String` row has been asked
for, so none is built.

## The program

```csharp
module Slugs

public list<string> Fields(string line)
Fields(line) -> String.Split(line, ",")

public string Slug(string title)
Slug(title) -> title |> String.Replace(" ", "-")
```

`Fields` compiles to `string:split(Line, <<",">>, all)`. `Slug` compiles to a call to
`'bs@String@Replace@3'`, a function written into the module, whose body is
`unicode:characters_to_binary(string:replace(S, Pattern, Replacement, all))`. No `String.beam`
ships and no `using` line is written.

## The rule

- **Two rows, both declared as B# source** in `bs_check:declared_rows/0`:

  | Row | Target | Signature |
  |---|---|---|
  | `String.Split/2` | `string:split/3`, with `all` | `list<string> Split(string s, string separator)` |
  | `String.Replace/3` | generated, over `string:replace/4` with `all` | `string Replace(string s, string pattern, string replacement)` |

- **`Split` cuts at every separator.** Ticket 96 Q1 wrote the call out: *"`String.Split` as
  `string:split(S, P, all)`"*. `all` is the row's constant third argument (F75's `{atom, A}`
  order entry).
- **`Replace` replaces every occurrence.** ENG-455 names `string:replace/4` and not `/3`.
  `/3` replaces the first occurrence only, so the fourth argument is there to say otherwise;
  `all` is what `Split` beside it takes and what Elixir's `String.replace` does. No ticket in
  `wayfinder/issues/` says anything else about `Replace` (searched 2026-12-03). This is a
  reading of the issue, recorded here so it can be corrected.
- **`Replace` is a `generated` row because `string:replace/4` does not answer a string.** It
  returns the pieces around each replacement, as a list of binaries. ENG-455 says each row
  returns `string`, so the row is a local function that joins them, written into the module
  that calls it as `List.Insert` is. Every piece is a string the caller passed or a slice of
  one, so the join is valid UTF-8.
- **Each row takes and returns `string`, never `binary`** (ENG-455). A `binary` argument is
  refused at the call as an argument the row does not accept.
- **Text is read as OTP's `string` reads it: by grapheme cluster.** An `e` followed by a
  combining accent is one character, so `String.Split("xéy", "e")` with a decomposed `é` cuts
  nothing, and `String.Replace` leaves it alone. Elixir's `String.split` and `String.replace`
  work on bytes and would cut the accent off its letter. Ticket 96 Q1 chose the OTP function,
  so the behaviour is OTP's. See *Findings*.
- **`String` is reserved on the terms `List` took** (ticket 96 Q6, ticket 67 Q6). It joined
  `bs_check:reserved_qualifiers/0`, and nothing else changed: `module String` is refused,
  `module Shop.Text.String` compiles, and under `using Shop.Text` a call written
  `String.Split(...)` is refused as meaning two things, with `Shop.Text.String.Split(...)`
  printed as what to write. An operation `String` lacks is refused by name, never as a missing
  import.

## The gate

`check-reserved-qualifiers.sh` had eight probes written around `List` and `Map`. A qualifier
added since is judged by one function, `judge_qualifier`, over five outputs: the row's value,
the beam's imports, `module <Q>`, `module Shop.Text.<Q>`, and the shadowed call. `String` is one
call to it, and the next qualifier is one more.

The imports are read as `module:function/arity`. A check on the module alone would pass a row
over `binary:split/3`, which answers the same on ASCII, and would say nothing at all about a row
over a BIF, since `erlang` is in every beam. The self-test's `q_byte_rows` stub is that
program.

## Findings

- **Printing a string with a character above U+00FF crashes `bsc`.** `bsc P Go` on a function
  returning `"a → b"` dies in `bsc:report_run/1`, whose `io:format("~s~n", ...)` needs `~ts`.
  It is on master before this feature and is not fixed here. The tests print `é` and `ï`, which
  are below the line, and count the pieces where they need a combining accent.
- **An empty separator or pattern matches nowhere.** `String.Split("abc", "")` is `["abc"]` and
  `String.Replace("abc", "", "+")` is `"abc"`, which is what `string:split/3` and
  `string:replace/4` do. Elixir's `String.split("abc", "")` is `["", "a", "b", "c", ""]`. No
  ticket reaches this, so OTP's stands, as F75 left `List.Seq(5, 1)`. No test pins it and
  LANGUAGE.md does not promise it.
- **The residual of a wrong return is `[string, ..]`.** `String.Split` returned as `list<int>`
  is refused naming a list with at least one string in it, because the empty list is a
  `list<int>` as well.

## Left

- **The other eleven rows**, each one line in `declared_rows/0` once a program needs it.
  `Length` counts grapheme clusters (ENG-455). `Join` is under both `List` and `String` in
  ticket 96's roster, and `Pad`'s arguments are not written down anywhere; both want a look at
  the tickets before a build.
- **The `bsc` crash on a wide character**, above. It will be met by the first program that
  prints text it has split.

## Scenarios

| Id | Given | Then |
|---|---|---|
| F76.1 | `String.Split(s, ",")` of `"a,b,,c"`; of `"abc"`; of `""`; `String.Split("a, b", ", ")` | `["a", "b", "", "c"]`; `["abc"]`; `[""]`; `["a", "b"]` |
| F76.2 | `String.Split("café;naïve", ";")`; `String.Split("1é2é3", "é")` | `["café", "naïve"]`; `["1", "2", "3"]` |
| F76.3 | the number of pieces of `String.Split` of `x`, `e` with a combining accent, `y`, at `"e"` | `1` |
| F76.4 | `String.Split` returned as `list<string>`; as `list<int>`; a `binary` as its text; as its separator | compiles; refused, naming `[string, ..]`; refused as argument 1 the row does not accept; as argument 2 |
| F76.5 | `s \|> String.Split(",")` | as the direct call |
| F76.6 | `String.Replace(s, "-", "+")` of `"a-b-c"`; of `"abc"`; `String.Replace("a-b-c", "-", "")` | `"a+b+c"`; `"abc"`; `"abc"` |
| F76.7 | `String.Replace("naïve café", "é", "è")` | `"naïve cafè"` |
| F76.8 | `String.Replace` of `x`, `e` with a combining accent, `y`, from `"e"` to `"o"` | the text unchanged |
| F76.9 | `String.Replace` returned as `string`; as `int`; its answer handed to `String.Split`; a `binary` as its replacement; `s \|> String.Replace("-", "+")` | compiles; refused; `["a", "b", "c"]`; refused as argument 3; as the direct call |
| F76.10 | one program calling both rows | its import chunk holds `string:split/3` and `string:replace/4` and no capitalised module; no `String.beam` is written |
| F76.11 | `module String`; `module Shop.Text.String` with its own `Split` | refused: *"`String` is a reserved qualifier"*; compiles and runs |
| F76.12 | `String.Split(s, ",")` under `using Shop.Text`; `Shop.Text.String.Split(s, ",")` in full | refused: *"`String` means two things here"*, printing `Shop.Text.String.Split(`; runs the user's function |
| F76.13 | `String.Frobnicate(s)`; `String.Split(s)` | *"`String` has no operation of that name"*, with no import advice; *"`String.Split` takes 2 arguments"* |
