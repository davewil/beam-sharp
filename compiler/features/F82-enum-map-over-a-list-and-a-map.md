# F82 — `Enum.Map` over a list and over a map, and `Enum.Sum`

**Status**      **built 2026-12-05**, not closed — 26 tests in `enum_map_tests`. Of the
                first 23, 22 were red on `52b6e81` before the row and one is a control, green
                before and after: the list-only rows. The last three, F82.9 to F82.11, were
                added on 2026-12-06 and were red before their fix.
                `check-reserved-qualifiers.sh` reads one output more for `Enum`, what one
                `Enum.Map` over a map and then over the list it answered prints, with three
                red cases for it in its self-test
**Implements**  [ticket 129](../../wayfinder/issues/129-what-enum-map-over-a-map-answers.md)
                (`Enum.Map` over a map answers a list) and
                [ticket 96](../../wayfinder/issues/96-standard-environment-breadth.md) Q5 (one
                `Enum`, the row chosen from the argument's type; over a map the function takes
                the key and the value). Decides nothing
**Closes**      nothing. Three rows of [ENG-453](https://linear.app/davewil/issue/ENG-453)'s
                roster, and the kind in the table's key that it describes
**Depends on**  F78 (`Enum` reserved, and the refusal of an argument that may be a list or a
                map), F75 (a row declared as B# source), F64 (a checker's note carried to the
                emitter by the call's position)
**Leaves**      `Enum.Sum`, `Enum.SortBy` and `Enum.WithIndex` over a map, which ticket 129
                holds; the rest of ENG-453's roster (`Filter`, `Reduce`, `Count` and the
                others)

## Why this one now

David asked on 2026-12-05 for an `Enum` row over a map, the piece F78 left with the words
*"plain until required"*. Ticket 96 Q5's own program maps over a map and sums the answer, and it
did not say what the map answers; ticket 129 settled that the same day.

## The program

```csharp
module Stockroom

public int Stock(map<string, int> counts)
Stock(counts) -> Enum.Sum(Enum.Map(counts, (sku, n) => n))

public list<string> Low(map<string, int> counts, int floor)
Low(counts, floor) -> [sku for (sku, n) in Enum.Map(counts, (sku, n) => (sku, n)) when n < floor]

public list<int> Restocked(list<int> shelves, int extra)
Restocked(shelves, extra) -> Enum.Map(shelves, n => n + extra)
```

Over `{ "nut" = 2, "bolt" = 5, "washer" = 40 }`, `Stock` prints `47` and `Low` with a floor of
10 prints `["bolt", "nut"]`. `Restocked` of `[1, 2]` and 10 prints `[11, 12]`. The program is
`examples/Stockroom/`.

`Restocked`'s call is `lists:map/2` at the site. The two over a map call
`'bs@Enum@Map@2@map'`, a function written into the module:

```erlang
'bs@Enum@Map@2@map'(M, F) ->
    [F(K, V) || {K, V} <- maps:to_list(M)].
```

## The rule

- **An `Enum` row's key ends in the kind of collection it is over.** `bs_check:declared_rows/0`
  holds `{'Enum', 'Map', 2, list}` over `lists:map/2`, `{'Enum', 'Map', 2, map}`, `generated`,
  and `{'Enum', 'Sum', 1, list}` over `lists:sum/1`. `Enum.SortBy` and `Enum.WithIndex` are
  `list` rows now. No other qualifier's key has a kind.
- **The row is picked from the first argument's type.** The first argument is typed once, on
  its own, before any row is looked at; the rest are typed under the row picked, which is what
  gives a lambda its parameters. A value that may be a map and cannot be a list picks the
  map's row where the operation has one, so `map<string, int> | :nothing` is told that
  `:nothing` is not accepted. Everything else is typed under the list's row, whose signature
  says what is wrong with it. A nest of such calls is typed once at each depth.
- **A call nothing reaches** has an argument of type `none`, which says nothing of the kind: it
  is typed under the first row the rest of the call is well typed under, so an arm that is
  warned about as unreachable compiles with either kind's function in it.
- **Over a map the function takes the key and the value, and the answer is a list** of what it
  gave for each entry (ticket 129). The items come in the order `maps:to_list/1` gives the
  entries, which is `Map.ToList`'s. Ticket 96 Q5 sketched the lowering as a fold over the map;
  the comprehension over `maps:to_list/1` is what keeps that order.
- **Each call picks for itself.** `Enum.Sum(Enum.Map(cs, (k, n) => n))` is two calls on one
  line, one over a map and one over the list it answers. The checker leaves a note of the row
  it typed each call under, keyed by the call's file and position, and the emitter reads it.
  Every such call has a note; one without would stop the compiler and never be emitted as a
  guess.
- **The generated function's name carries the kind**, `bs@Enum@Map@2@map`, and so do the two
  rows that were generated already: `bs@Enum@SortBy@2@list` and `bs@Enum@WithIndex@1@list`.
- **A first argument already refused picks no row by its type, so the row is picked by what
  fits.** The first row the rest of the call is well typed under; failing that, the first whose
  lambda has that row's number of parameters (a lambda written as the argument, or in a
  `switch` arm, tuple, list or brace there, which is where the row's function type reaches), so the lambda's body is read and what it gets
  wrong is reported. Before 2026-12-06 the list's row was taken whatever the lambda's shape,
  and a two-parameter lambda was told it had no arrow to take its type from.
- **An argument that may be a list or a map is refused once, naming both**, by F78's check.
  The other arguments are not typed, since neither row is there to type them, so the refusal
  is the only one whichever kind's function was written.
- **An operation with a list's row alone refuses a map** as an argument it does not accept:
  `Enum.Sum`, `Enum.SortBy` and `Enum.WithIndex` (ticket 129 holds each).

## The gate

`judge_enum` in `check-reserved-qualifiers.sh` reads an eighth output:
`Enum.Map(Enum.Map(counts, (sku, n) => n * 2), n => n + 1)` over `{ "nut" = 2, "bolt" = 5 }`,
which must print `[11, 5]`. Its self-test holds three red cases for it: `Enum` with no `Map`,
which is trunk before this feature; a list's row alone, where the map is refused; and the map's
row answering a map, which the outer call cannot take.

## Scenarios

| Id | Given | Then |
|---|---|---|
| F82.1 | `Enum.Map(counts, (sku, n) => n * 2)` over `{ "nut" = 2, "bolt" = 5 }`; over an empty map; `(sku, n) => sku`; a map of 200 entries mapped to its pairs | `[10, 4]`; `[]`; `["bolt", "nut"]`; equal to `Map.ToList` of the same map |
| F82.2 | the call returned as `list<int>`; as `list<string>`; as `map<string, int>`; a map literal and `Map.FromList(…)` as the argument | compiles; the two others refused: *"returns a value its signature does not declare"*; each picks the map's row |
| F82.3 | `Enum.Map(xs, x => x * 2)` of `[1, 2, 3]` | `[2, 4, 6]` |
| F82.4 | `Enum.Sum(xs)` of `[1, 2, 3]`; `Enum.Sum(Enum.Map(cs, (k, n) => n))` over the map | `6`; `7` |
| F82.5 | twenty calls over a map nested in one another; a named function of two parameters over a map; two files of one module with a call at the same line and column, one of each kind; `Enum.Map(Enum.Map(cs, (k, n) => n), n => n + 1)`; `cs \|> Enum.Map((k, n) => n)`; `Enum.Map(ms, m => Enum.Map(m, (k, n) => n))` over a list of maps; `Enum.SortBy(Enum.WithIndex(xs), First)` | compiles and runs; `[7, 4]`; each call its own kind; `[6, 3]`; `[5, 2]`; `[[5, 2], []]`; as before F82 |
| F82.6 | an argument typed `list<int> \| map<string, int>`, with a one-parameter function and with a two-parameter one; `map<string, int> \| :nothing`; an unreachable arm calling `Enum.Map` with either kind's function; `Enum.Map(xs)`; `int`; `term`; a map handed to `Enum.Sum`, `Enum.SortBy`, `Enum.WithIndex`; a one-parameter function over a map; a two-parameter one over a list | each refused once: *"may be a list or a map"*; refused once, naming `:nothing` and not the map; compiles; *"`Enum.Map` takes 2 arguments"*; the next five refused as an argument the operation does not accept; the last two refused: *"a lambda in Go has no arrow to take its type from"* |
| F82.7 | a program calling both kinds and `Enum.Sum` | its import chunk holds `lists:map/2`, `lists:sum/1` and `maps:to_list/1` and no capitalised module; no `Enum.beam` is written |
| F82.8 | `Enum.Map(Nope(m), (k, v) => v)`, where nothing declares `Nope` | one error, naming `Nope/1`; the lambda is not blamed as well |
| F82.9 | `Enum.Map(Nope(m), (k, v) => Other(v))`; the same with `v => Other(v)` | two errors each, naming `Nope/1` and `Other/1`; neither says the lambda has *"no arrow to take its type from"* |
| F82.11 | `Enum.Map(Nope(m), b switch { true => (k, v) => Other(v), false => (k, v) => v })` | two errors, `Nope/1` and `Other/1`: lambdas in the arms of a `switch` are the call's own, and choose the map's row |
| F82.10 | `Enum.Map(Nope(m), (k, v) => List.Map(v, (a, b) => a))`; `Enum.Map(Nope(x => x), (k, v) => Other(v))` | the first blames the inner lambda, which no row would fit, and not the outer; the second reports `Other/1`. A lambda in another call's arguments does not choose this call's row |
