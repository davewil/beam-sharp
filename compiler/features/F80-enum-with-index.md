# F80 — `Enum.WithIndex` over a list

**Status**      **built 2026-12-05**, not closed — 11 tests in `enum_with_index_tests`, 9 red on
                `1dd8496` and two controls green before and after (a third, the two-argument
                call, was a control until the review tightened it).
                `check-reserved-qualifiers.sh` reads one output more for `Enum`, what
                numbering `["a", "b"]` prints; seen red on `1dd8496`, with three red cases
                for it in its self-test
**Implements**  [ticket 126](../../wayfinder/issues/126-numbering-a-lists-items.md) (numbering
                a list's items is `Enum.WithIndex`, the item first and its place second,
                counting from 0, and `List.WithIndex` is refused). Decides nothing
**Closes**      [ENG-1133](https://linear.app/davewil/issue/ENG-1133). The row is not on
                [ENG-453](https://linear.app/davewil/issue/ENG-453)'s roster, which ticket 96
                wrote before ticket 126 named it
**Depends on**  F78 (`Enum` reserved, and the refusal of an argument that may be a list or a
                map), F75 (a `generated` row written from Erlang text)
**Leaves**      `Enum.WithIndex` over a `map`, and a second argument saying where the count
                starts: ticket 126 asked neither

## Why this one now

Advent of Code 2026 Day 3 numbered a grid's rows with a helper that zipped the rows against
`List.Seq`, walking the list twice. Ticket 126 named the operation on 2026-12-03, and David asked
for the build on 2026-12-05.

## The program

```csharp
module Podium

public list<(string, int)> Places(list<string> finishers)
Places(finishers) -> [(name, place + 1) for (name, place) in Enum.WithIndex(finishers)]

public list<string> Medals(list<string> finishers)
Medals(finishers) -> [name for (name, place) in Enum.WithIndex(finishers) when place < 3]
```

`bsc Podium Places '["Asha","Ben","Chidi","Dee"]'` prints
`[("Asha", 1), ("Ben", 2), ("Chidi", 3), ("Dee", 4)]`, and `Medals` of the same list is
`["Asha", "Ben", "Chidi"]`. The program is `examples/Podium/`.

Each call compiles to a call to `'bs@Enum@WithIndex@1@list'`, a function written into the module:

```erlang
'bs@Enum@WithIndex@1@list'(Xs) ->
    lists:zip(Xs, lists:seq(0, length(Xs) - 1)).
```

## The rule

- **One row, declared as B# source** in `bs_check:declared_rows/0`: `{'Enum', 'WithIndex', 1, list}` (the kind joined the key in F82),
  `generated`, with the signature `list<(T, int)> WithIndex<T>(list<T> xs)`, which is ticket
  126's.
- **The item comes first and its place second, and the first place is 0.** No OTP function
  answers in that order, so the row is `generated`, as `List.Insert` is: the list zipped with
  the places from 0, over `lists:zip/2` and `lists:seq/2`. `lists:enumerate/2` gives the
  pairs the other way round, so it would need the same generated function and saves nothing.
  It was the first cut's, and was moved off on 2026-12-06 while the floor was still read as
  OTP 24; the floor has since been set at OTP 27 (ticket 13), where either builds.
- **The answer is a list of pairs**, so a comprehension takes each apart with `(x, i)` and needs
  no annotation, and `Enum.SortBy` takes the answer as any list.
- **Only a list has a row.** A `map`, an `int` and a `term` are each refused as an argument the
  row does not accept. An argument that may be a list or a map is refused naming both, by F78's
  check, which every row of `Enum` passes through.
- **`List.WithIndex` stays refused**, as an operation `List` does not have (ticket 126).

## The gate

`check-reserved-qualifiers.sh` already judged `Enum` over six outputs. `judge_enum` reads a
seventh: `Enum.WithIndex(xs)` of `["a", "b"]`, which must print `[("a", 0), ("b", 1)]`. Its
self-test holds three red cases for it: `Enum` with no operation of the name, which is trunk
before this feature; the place first, which is `lists:enumerate/2` handed back as it comes; and
the count from 1.

## Scenarios

| Id | Given | Then |
|---|---|---|
| F80.1 | `Enum.WithIndex(xs)` of `["a", "b"]`; of `["x", "x", "y"]`; of `[]`; of `["a"]` | `[("a", 0), ("b", 1)]`; `[("x", 0), ("x", 1), ("y", 2)]`; `[]`; `[("a", 0)]` |
| F80.2 | the call returned as `list<(string, int)>`; as `list<(int, string)>`; `[x + i for (x, i) in Enum.WithIndex(xs)]` of `[10, 20, 30]` | compiles; refused: *"returns a value its signature does not declare"*; `[10, 21, 32]` |
| F80.3 | `xs \|> Enum.WithIndex()` of `[3, 1]`; `Enum.SortBy(Enum.WithIndex(xs), First)` of `[3, 1, 2]` | `[(3, 0), (1, 1)]`; `[(1, 1), (2, 2), (3, 0)]` |
| F80.4 | an argument typed `map<string, int>`; `int`; `term`; `list<int> \| map<string, int>`; `Enum.WithIndex(xs, 1)` | the first three refused as an argument the row does not accept, with nothing said of two kinds; refused once: *"may be a list or a map"*; refused: *"`Enum.WithIndex` takes 1 argument"* |
| F80.5 | `List.WithIndex(xs)` | *"has no operation of that name"*, with no import advice |
| F80.6 | a program calling the row | its import chunk holds `lists:zip/2` and `lists:seq/2`, nothing named `lists:enumerate`, and no capitalised module; no `Enum.beam` is written |
