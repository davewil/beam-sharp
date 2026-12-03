# F77 — `Int.FromString`, the plain form

**Status**      **built 2026-12-03**, not closed — 17 tests in `int_rows_tests`. Of the first
                16, 14 were red on `03fddb6` and two controls green before and after; the
                seventeenth came from the cold review and was red until `bsc`'s crash line
                could print text beyond Latin-1.
                `check-reserved-qualifiers.sh` judges `Int` beside `String` and reads one
                output more for it, what a failed conversion prints; seen red on `03fddb6`
                over five of the six outputs, with four red cases over `Int` in its self-test
                and one green beside them
**Implements**  [ticket 97](../../wayfinder/issues/97-conversions.md) Q1 (the spelling is
                `Target.FromSource`) and Q2 (a conversion that can fail is a pair, and the
                plain form crashes naming the text),
                [ticket 123](../../wayfinder/issues/123-what-a-failed-conversion-raises.md)
                (what it raises), and
                [ticket 96](../../wayfinder/issues/96-standard-environment-breadth.md) Q6 (the
                qualifier is reserved). Decides nothing
**Closes**      [ENG-462](https://linear.app/davewil/issue/ENG-462) **in part**: one form of
                one row, and the reservation of `Int`
**Depends on**  F75 (a row's signature as B# source, a `generated` row written from Erlang
                text), F62 (the row table), F32 (the reservation and its three refusals)
**Leaves**      `Int.?FromString`, the form that returns a `result<int, string>`: it waits on
                the `?` marker ([ENG-324](https://linear.app/davewil/issue/ENG-324)). The other
                rows ENG-462 names: `String.FromInt`, `String.FromFloat`, `String.FromAtom`,
                `String.FromBinary`, `Float.FromString`, and `Int.Truncate`, `Round`, `Floor`
                and `Ceiling`. Each is refused today as an operation its qualifier does not
                have. What `Float.FromString`'s plain form raises was not asked (ticket 123)

## Why this one now

David's rule for the Advent of Code 2026 programs (2026-12-02) is to fill a gap when a program
needs it. Those programs read their numbers through a foreign declaration,
`using :erlang { int binary_to_integer(binary b) }`. `Int.FromString(s)` was refused with *"Int
is called but never imported: add `using Int`"*, advice that could not work. Ticket 97 decided
the row on 2026-09-25, and ticket 123 decided on 2026-12-03 the one thing it left open: what the
plain form raises. No other conversion has been asked for, so none is built.

## The program

```csharp
module Basket

public int Quantity(string field)
Quantity(f) -> Int.FromString(f)

public int Total(string line)
Total(line) -> List.Sum([Int.FromString(f) for f in String.Split(line, ",")])
```

`bsc Basket Quantity '"42"'` prints `42`. `bsc Basket Quantity '"1x"'` prints
`crashed: badarg "1x"` and exits 1. `bsc Basket Total '"10,2o,30"'` prints `crashed: badarg "2o"`:
the crash names the field that was no number, not the line. The program is `examples/Basket/`.

`Quantity` compiles to a call to `'bs@Int@FromString@1'`, a function written into the module:

```erlang
'bs@Int@FromString@1'(S) ->
    try erlang:binary_to_integer(S)
    catch error:badarg -> erlang:error({badarg, S})
    end.
```

No `Int.beam` ships and no `using` line is written.

## The rule

- **One row, declared as B# source** in `bs_check:declared_rows/0`: `{'Int', 'FromString', 1}`,
  `generated`, with the signature `int FromString(string s)`.
- **Text that is an integer is that integer**, as OTP's `binary_to_integer/1` reads it (ENG-462
  names the function).
- **Text that is no integer crashes with the tagged pair `(:badarg, text)`.** Ticket 123 decided
  it. `binary_to_integer/1` raises a bare `badarg`, which names nothing, so the row catches it
  and raises one that carries the text. `bsc` prints a two-element reason as its tag and its
  detail, so the line is `crashed: badarg "1x"`.
- **The row is `generated` because of that catch.** A row with an OTP target is a remote call
  at the site, and a `try` cannot be written into a row's target. The function is written into
  the module that calls it, as `List.Insert` and `String.Replace` are.
- **The text is a `string`, never a `binary`** (ticket 97: `Int.FromString(string)`). A `binary`
  or an `int` argument is refused at the call as an argument the row does not accept.
- **`Int` is reserved on the terms `List` took** (ticket 96 Q6, ticket 67 Q6). It joined
  `bs_check:reserved_qualifiers/0`, and nothing else changed: `module Int` is refused,
  `module Shop.Numbers.Int` compiles, and under `using Shop.Numbers` a call written
  `Int.FromString(...)` is refused as meaning two things, with
  `Shop.Numbers.Int.FromString(...)` printed as what to write. An operation `Int` lacks is
  refused by name, never as a missing import.

## The gate

`check-reserved-qualifiers.sh` judges `Int` with the function it judges `String` with,
`judge_qualifier`, over the same five outputs. The probe is `Int.FromString(s)` of `"42"`, and
the beam must import `erlang:binary_to_integer/1`.

The imports are read as `module:function/arity` for the reason F76 gives: `erlang` is in every
beam, so a check on the module alone says nothing about a row over a BIF. The self-test's
`i_other_bif` stub is the right answer from `list_to_integer/1`, a different function of the
same module.

None of the five outputs can see what a failed conversion raises, which is the half ticket 123
decided. So `judge_int` reads a sixth: the same program run on `"1x"`, which must print
`crashed: badarg "1x"`. Its two red stubs are the two other things the row could raise. Each was
built as a mutant and printed exactly its stub's line, and each turned the same three tests red:

| Mutant | The gate printed | Tests red |
|---|---|---|
| the text raised alone, `erlang:error(S)`, the answer ticket 123 did not take | `crashed: error:<<"1x">>` | F77.2's two and F77.5's second |
| no `try`, OTP's own `badarg` let through | `crashed: error:badarg` | the same three |

## Findings

- **Reserving `Int` changes what an unbuilt `Int.` call prints.** On `03fddb6`
  `Int.FromString(f)` was refused as *"Int is called but never imported"*, `Int` being read as
  a module nobody imported. `Int.Round(2.5)`, `Int.FromFloat(2.5)` and `Int.Truncate(2.5)` are
  now refused as operations `Int` does not have (measured), which is true of each.
- **What `binary_to_integer/1` takes as an integer** (measured on the BIF, OTP 28; Elixir
  1.20.4's `String.to_integer` agrees on each it was asked): a leading `+` or `-`, leading
  zeros, and any number of digits, so `"+7"` is `7`, `"007"` is `7` and thirty digits are a
  bignum. It refuses the empty string, a space on either side, a trailing newline, `"1.5"`,
  `"1e3"`, `"1_000"`, `"0x1F"`, and digits that are not ASCII. So a line read from a file wants
  its newline cut before it is converted. The tests pin `"42"`, `"-7"` and `"0"`, and four
  refusals; nothing pins the rest.
- **The generated function writes the BIF with its module**, `erlang:binary_to_integer(S)`,
  where ticket 123's delta wrote it bare. The two compile to the same call and nothing an author
  writes could change which function it is: a B# function's name starts with a capital. F77.10
  is the shape the Advent of Code programs will pass through: a module that still declares
  `using :erlang { int binary_to_integer(binary b) }` and calls the row beside it.
- **`bsc`'s crash line could not print text beyond Latin-1** (found by the cold review).
  `Quantity` of `"€5"` raised the right pair and then the CLI itself died in `io:format`, exit
  127, because `report_run/1` printed the detail with `~s`. That clause prints with `~ts` now.
  What it prints follows the terminal: `crashed: badarg "€5"` where the locale is UTF-8, and
  `crashed: badarg "\x{20AC}5"`, Erlang's escape, under `C` or no locale at all. F77.2 pins
  both by setting the locale itself. The fault was older than this row and is wider than it:
  the line that prints a returned value, and four lines in `bs_repl.erl`, still use `~s`, so
  `Same(s) -> s` of `"€5"` kills the CLI the same way (measured). Those are not touched here:
  the returned value is [ENG-610](https://linear.app/davewil/issue/ENG-610), open since before
  this row.
- **The comprehension is written `for f in`, not `for string f in`.** The second is refused,
  *"`string` cannot name a pattern"*: that is the pattern rule's and no part of this row.

## Left

- **`Int.?FromString`**, with the marker.
- **The other conversion rows**, each one line in `declared_rows/0`. `Float.FromString`'s plain
  form needs ticket 123's question asked of it first.
- **`Foreign`'s `binary_to_integer` declaration** can go once a program there wants the
  crash-free form; ENG-462 says so, and it is not done here.

## Scenarios

| Id | Given | Then |
|---|---|---|
| F77.1 | `Int.FromString(f)` of `"42"`; of `"-7"`; of `"0"` | `42`; `-7`; `0` |
| F77.2 | `bsc P Quantity '"1x"'`; the same of `""`, `"1.5"` and `"twelve"` | prints `crashed: badarg "1x"` and exits 1; `crashed: badarg ""`, `crashed: badarg "1.5"`, `crashed: badarg "twelve"`; of `"€5"` and of `"٣"` under a UTF-8 locale, `crashed: badarg "€5"` and `crashed: badarg "٣"`; of `"€5"` under `LC_ALL=C`, `crashed: badarg "\x{20AC}5"` |
| F77.3 | `Int.FromString(f) + 1` of `"42"`; the call returned as `string`; a `binary` as its text; an `int` | `43`; refused: *"returns a value its signature does not declare"*; refused as argument 1 the row does not accept; refused the same way |
| F77.4 | `f \|> Int.FromString()` | as the direct call |
| F77.5 | `List.Sum([Int.FromString(f) for f in String.Split(line, ",")])` of `"10,20,30"`; of `"10,2o,30"` | `60`; `crashed: badarg "2o"`, exit 1 |
| F77.6 | a program calling the row | its import chunk holds `erlang:binary_to_integer/1` and no capitalised module; no `Int.beam` is written |
| F77.7 | `module Int`; `module Shop.Numbers.Int` with its own `FromString` | refused: *"`Int` is a reserved qualifier"*; compiles and runs |
| F77.8 | `Int.FromString(s)` under `using Shop.Numbers`; `Shop.Numbers.Int.FromString(s)` in full | refused: *"`Int` means two things here"*, printing `Shop.Numbers.Int.FromString(`; runs the user's function |
| F77.9 | `Int.Frobnicate(s)`; `Int.FromString(s, 16)` | *"`Int` has no operation of that name"*, with no import advice; *"`Int.FromString` takes 1 argument"* |
| F77.10 | `Int.FromString(f) + :erlang.binary_to_integer(f)` of `"42"`, in a module that declares the foreign function | `84` |
