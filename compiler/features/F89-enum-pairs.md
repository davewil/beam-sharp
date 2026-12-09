# F89 — `Enum.At`, `Max`, `Min`, `MaxBy`, `MinBy` and `Find`, each a pair

**Status**      **built 2026-12-09**, not closed — 16 tests in `enum_pairs_tests`, 15 of them red
                before the rows went in; the 16th was green for the wrong reason and was tightened
                (see *Findings*). `check-reserved-qualifiers.sh` gained P16 to P18, with six red
                cases for them in its self-test
**Implements**  [ticket 96](../../wayfinder/issues/96-standard-environment-breadth.md) Q3 (every
                operation that can find nothing is a pair, the plain name crashing),
                [ticket 108](../../wayfinder/issues/108-the-second-forms-spelling.md) (the `?` after
                the qualifier's dot), and [ticket 138](../../wayfinder/issues/138-where-max-min-find-and-at-live.md)
                (the six live under `Enum` and are refused under `List`; `Enum.At` counts from 0
                and a negative index from the end). Decides nothing: which of equal keys `MaxBy` keeps is built
                as Elixir's and open in [ticket 139](../../wayfinder/issues/139-which-of-equal-keys-max-by-keeps.md)
**Closes**      [ENG-324](https://linear.app/davewil/issue/ENG-324) **in part**: six more pairs
**Depends on**  F88 (a pair's rows and generated second forms), F81 (the marker), F78 (`Enum`'s
                rows keyed by the kind of collection), F75 (a row's signature as B# source)
**Leaves**      `Map.Find` and `Map.Update/3`; the six over a `map`; ticket 139. See *Left*

## Why this one now

Ticket 131's agents hand-wrote a largest-of-a-list, a first-match and an index read in clause
heads, and the AoC cheat sheet told them to. Ticket 138 put the six under `Enum` the day they
were to be built.

## The program

```csharp
module Desk

type Order = (int, int)

public int Biggest(list<Order> orders)
Biggest(orders) -> Id(Enum.MaxBy(orders, o => Total(o)))

public int Smallest(list<Order> orders)
Smallest(orders) -> Id(Enum.MinBy(orders, o => Total(o)))

public int FirstUnder(list<Order> orders, int limit)
FirstUnder(orders, limit) -> Enum.?Find(orders, o => Total(o) < limit) switch {
    :nothing => 0,
    o        => Id(o)
}

public int Third(list<Order> orders)
Third(orders) -> Id(Enum.At(orders, 2))

private int Id(Order o)
Id((id, _)) -> id

private int Total(Order o)
Total((_, t)) -> t
```

Over `[(1, 900), (2, 300), (3, 700), (4, 100)]`, where the largest id has the smallest total,
`Biggest` is `1`, `Smallest` is `4`, `FirstUnder` 500 is `2` (two orders are under it), and
`Third` is `3`. `FirstUnder` 50 and `FirstUnder` of `[]` are `0`.

## The rule

Twelve rows in `bs_check:declared_rows/0`, each keyed `{'Enum', Name, Arity, list}` as
`Enum.SortBy` is:

| Row | Target | Signature |
|---|---|---|
| `Enum.Max/1` | `lists:max/1` | `T Max<T>(list<T> xs)` |
| `Enum.Min/1` | `lists:min/1` | `T Min<T>(list<T> xs)` |
| `Enum.MaxBy/2`, `Enum.MinBy/2` | generated | `T MaxBy<T, K>(list<T> xs, fn(T) -> K key)` |
| `Enum.Find/2` | generated | `T Find<T>(list<T> xs, fn(T) -> bool pred)` |
| `Enum.At/2` | generated | `T At<T>(list<T> xs, int i)` |
| each `?` form | generated | the same, answering `option<T>` |

- **A plain form crashes for want of a clause.** `lists:max/1` and `lists:min/1` have none for
  `[]`, and the generated plain forms are written with none where nothing answers, so every one
  prints `crashed: error:function_clause`, as `List.Last` does.
- **`MaxBy` and `MinBy` compare the key and keep the first of
  equal keys**, as Elixir's `max_by` and `min_by` do. No ticket decided this; some answer had to
  be built, and ticket 139 asks whether Elixir's is the one. The comparison that replaces the best so
  far is strict.
- **`Find` answers the first element its function accepts.** The marked form is OTP's
  `lists:search/2`, answering `nothing` for `false`.
- **`At` counts from 0, and a negative index counts from the end**: `-1` is the last element and
  `-length` the first. The marked form answers `nothing` past either end.
- **The function's parameter is the element.** `Enum.Find(xs, x => …)` over a `list<int>` types
  `x` as an `int`, through the row's signature as `Enum.SortBy`'s does, so no checker clause was
  added.
- **Under `List` each is refused** as an operation `List` does not have, by the same table that
  refuses `List.SortBy`. Over a `map` each is refused for its argument.
- **`Enum` now has pairs**, so `Enum.?Sum(xs)` is told the second forms `Enum` has.

## The gate

`check-reserved-qualifiers.sh` P16 reads `(Enum.?Max(xs), Enum.?MinBy(xs, x => 0 - x),
Enum.?Find(xs, x => x > 4), Enum.?At(xs, 0 - 1), Enum.?Max(ys))` over `[3, 7, 5]` and `[]` and
requires `(7, 7, 7, 5, :nothing)`. P17 runs `Enum.Max` over `[]` and requires a crash; P18 writes
`List.Max` and requires it refused as an operation `List` lacks. The self-test's six red cases are
trunk before F89, `?MinBy` comparing elements instead of keys, `?Find` answering the last match,
`?At` counting a negative index from the front, `Enum.Max` answering `:nothing`, and `List.Max`
accepted.

`check-status-claims.sh` probed `Enum.At` as its decided-but-refused control. With `Enum.At`
built, the control moves to `Map.Update/3`, decided by ticket 118 Q4 and refused today.

## Findings

- **`test` is a keyword.** The first cut named `Find`'s function `test` in its signature, and
  every call to `Find` stopped parsing; ticket 133's test declarations took the word. It is
  `pred`.
- **A refused-today test can pass for the wrong reason.** `the_function_takes_the_element_test`
  was green before the rows, because `Enum.Find` was refused as unknown. It now also requires the
  refusal not to be an unknown operation's: a compiler without the rows prints *"`Enum` has
  no operation of that name"* for the same call, so the test is red there and green here.
- **A literal empty list compiles.** `Enum.Max([])` returned as an `int` is accepted and crashes
  when run, as `List.First([])` is: the element type of `[]` is `none`, which every type
  contains.
- **What the crash says** is `function_clause` for all six, naming nothing. That is
  [ENG-1181](https://linear.app/davewil/issue/ENG-1181)'s question, which F88 raised for `List`.

## Left

- **`Map.Find` and `Map.Update/3`**, as F81 and F88 left them.
- **The six over a `map`.** Elixir's `Enum.max` and the rest take a map as a list of pairs; ticket
  138 placed the six and did not ask about maps, and `Enum.Map` over a map is its own row (ticket
  129). No map rows were added: [ENG-1200](https://linear.app/davewil/issue/ENG-1200).
- **Which of equal keys `MaxBy` and `MinBy` keep**, built as Elixir's, is
  [ticket 139](../../wayfinder/issues/139-which-of-equal-keys-max-by-keeps.md).

## Scenarios

| Id | Given | Then |
|---|---|---|
| F89.1 | the `Desk` program over `[(1, 900), (2, 300), (3, 700), (4, 100)]` and `[]` | `Biggest` `1`; `Smallest` `4`; `FirstUnder` 500 `2`, 50 `0`, of `[]` `0`; `Third` `3` |
| F89.2 | `Enum.Max` of `[3, 7, 5]`; `Enum.Min` of `[5, 3, 7]`; each marked form | `7`; `3`; the same |
| F89.3 | `Enum.MaxBy(xs, x => 0 - x)` of `[3, 1, 5]`; `MinBy` of `[3, 5, 1]`; keys `x % 2` with ties | `1`; `5`; the first of equal keys |
| F89.4 | `Enum.Find(xs, x => x > 4)` of `[3, 6, 8]`; its marked form; `?Find` of `x > 9` | `6`; `6`; `:nothing` |
| F89.5 | `Enum.At` of `[3, 5, 7]` at `0`, `2`, `-1`, `-3`; `Enum.?At` at `3`, `-4`, and of `[]` | `3`, `7`, `7`, `3`; `:nothing` each |
| F89.6 | each plain form over `[]`, `Find` with no match, `At` past either end; each marked form over `[]` | `crashed:`, exit 1; `:nothing`, exit 0 |
| F89.7 | each plain form over `list<string>` returned as `string`; as `int`; each marked form returned as `int`; a `Find` predicate splitting an `int` | compiles; refused; refused, naming `:nothing`; refused, not as an unknown operation |
| F89.8 | `Enum.?Max(xs) switch` with a `:nothing` arm; with none | answers `7` and `0`; refused, naming `:nothing` |
| F89.9 | `List.Max`, `Min`, `MaxBy`, `MinBy`, `Find`, `At`, `?Max` | each refused as an operation `List` lacks, while the `Enum` spelling compiles |
| F89.10 | `Enum.Max(m)` of a `map<int, int>` | refused, naming `Enum.Max`, not as an unknown operation |
| F89.11 | one program calling `Max`, `Min`, `?MaxBy`, `At` and `?Find` | its `.abstr` calls `lists:max/1` and `lists:min/1`; its import chunk names no capitalised module |
| F89.12 | `Enum.?Sum(xs)` | *"`Enum.Sum` has no second form"*, naming `Enum.?Max` and `Enum.?Find` |
