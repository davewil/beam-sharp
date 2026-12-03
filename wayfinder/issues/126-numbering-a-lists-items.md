# 126 — Is numbering a list's items written `Enum.WithIndex`?

Type: grilling
Status: resolved 2026-12-03 — [ENG-1135](https://linear.app/davewil/issue/ENG-1135). Raised 2026-12-03 by David,
after AoC 2026 Day 3 numbered its rows with a helper
([ENG-1133](https://linear.app/davewil/issue/ENG-1133)); one round, two questions
Blocked by: —

## Why this is raised

A grid arrives as a list of rows, and a position on it needs the row's number.
[Day 3](../../aoc/2026/Day03/day03.bs) carries a helper for that.

```csharp
private list<(int, string)> Numbered(list<string> rows)
Numbered(rows) -> List.Zip(List.Seq(0, List.Length(rows) - 1), rows)
```

It walks the list twice, once for its length and once for the zip. The columns of a row are
numbered another way, by a function that carries the count through its clause heads.

**No ticket names an operation that pairs each item with its place.** Searched 2026-12-03:
`wayfinder/issues/`, `LANGUAGE.md`, `CONTEXT.md`, `STANDARD-ENVIRONMENT.md` and
`compiler/features/` for `WithIndex`, `with_index`, `Indexed` and `Enumerate`, and Linear's
project for `WithIndex`. [96](96-standard-environment-breadth.md)'s roster and
[118](118-the-list-and-map-rows-that-need-a-decision.md) have no row for it, and the roster
[ENG-453](https://linear.app/davewil/issue/ENG-453) gives `Enum` does not list it.

Three decided rules bear on it, and they do not agree.

| Rule | What it points at | Measured |
|---|---|---|
| 96 Q1: the OTP function that already does it | `lists:enumerate/1` | `[{1,a},{2,b}]`: the place first, counting from 1 (OTP 28) |
| 96 Q2 and 118: Elixir's name and behaviour | `Enum.with_index/1` | `[{"a", 0}, {"b", 1}]`: the item first, counting from 0 (Elixir 1.20.4) |
| 96 Q5: one `Enum`, with `List` holding *"only what is specific to each"* | `Enum`, or `List` | Elixir has no `List.with_index`, and its `Enum.with_index` numbers a map too, in an order the map picks: `%{a: 1, b: 2}` came back `[{{:b, 2}, 0}, {{:a, 1}, 1}]` |

Measured on the compiler trunk has at `74e0339` (its source last changed at `e2da295`), OTP 28:
`Enum.WithIndex(xs)` is *"Enum is called but never imported"*, and `List.WithIndex(xs)` is
*"`List` has no operation of that name"*. An author's own compiles and runs:

```csharp
public list<(T, int)> WithIndex<T>(list<T> xs)
WithIndex(xs) -> List.Zip(xs, List.Seq(0, List.Length(xs) - 1))
```

`WithIndex(["a", "b"])` is `[("a", 0), ("b", 1)]`, and `WithIndex([])` is `[]`.

## Round 1

The two questions are independent.

**Q1. Is it `Enum.WithIndex`, with `List.WithIndex` refused?**

```csharp
private list<(int, int)> Spots(list<string> rows)
Spots(rows) -> [(r, c) for (row, r) in Enum.WithIndex(rows) for int c in Cols(row, 0)]
```

Under yes this compiles, and `List.WithIndex(rows)` stays refused as an operation `List` does
not have. That is what [124](124-where-sort-by-lives.md) answered for `SortBy`. Under no it is
written `List.WithIndex(rows)`, beside `List.Zip` and `List.Seq`, and `Enum` gets no such row.

Compiler delta under yes: one row keyed by its argument's kind,
`{'Enum', 'WithIndex', 1, list}`. The key's new shape, and `'Enum'` in
`bs_check:reserved_qualifiers/0`, are ENG-453's delta. That issue is In Progress for
`Enum.SortBy`, so once it lands this row adds only itself. Under no: one row in
`bs_check:declared_rows/0`, `{'List', 'WithIndex', 1}`, and nothing else.

**Lean (Claude, 2026-12-03): yes.** It is ticket 124's answer again. One rule for where an
operation over a collection lives is easier to hold than judging each one for whether it is
specific to a list, and the name is then Elixir's in Elixir's place (96 Q2).

**Q2. Does it give the item first and its place second, counting from 0, as Elixir's does?**

```csharp
public list<(string, int)> Numbered(list<string> rows)
Numbered(rows) -> Enum.WithIndex(rows)

// Numbered(["a", "b"])
```

Under yes the answer is `[("a", 0), ("b", 1)]`, and a generator over it reads
`for (row, r) in`. No OTP function answers in that order, so the row is `generated`: a local
function written into the module that calls it, as `List.Insert` is. Its signature is
`list<(T, int)> WithIndex<T>(list<T> xs)`, which compiles today as an author's own function
(above).

Under no the answer is `[(1, "a"), (2, "b")]`. That is OTP's `lists:enumerate/1` as it stands,
the place first and counting from 1, and a generator reads `for (r, row) in`. The row is
declared: `{lists, enumerate}`, `[1]`, and the signature
`list<(int, T)> WithIndex<T>(list<T> xs)`.

Day 3's two answers are the same under either, because its positions are only ever compared
with each other.

Compiler delta under yes: one `generated` row and its `bs_emit:reserved_form/1` clause. Under
no: one declared row, and nothing in the emitter changes.

**Lean (Claude, 2026-12-03): yes.** Elixir's behaviour is what ticket 118 chose for `Zip`,
`Flatten`, `Insert` and `Update`. `List.Insert` already counts from 0, which 118 Q3 took from
Elixir: `List.Insert([1, 2], 0, 9)` is `[9, 1, 2]` (measured). And the name is Elixir's, so an
answer in OTP's order under it would be a place where the name says one thing and the value
another.

**Held:**

- Under a yes to Q1, what `Enum.WithIndex` does over a map. It joins the two questions ticket
  124 held about `Enum.SortBy` over a map. The row this ticket decides is the `list` one.
- A second argument saying where the count starts. Elixir's `Enum.with_index(xs, 1)` and OTP's
  `lists:enumerate/2` each take one. No program here needs it.

**Answered 2026-12-03 (David): Q1 yes, Q2 yes.** The lean put to him was yes to each, and it
was in this file under each question when he answered. His words were *"Yes to all three"*,
given once to these two and to the one in [125](125-is-there-a-set.md).

- **Q1.** Numbering a list's items is `Enum.WithIndex`. `List.WithIndex` is refused as an
  operation `List` does not have.
- **Q2.** It gives the item first and its place second, counting from 0:
  `Enum.WithIndex(["a", "b"])` is `[("a", 0), ("b", 1)]`. The row is `generated`.

The two held questions are not asked here. The row this decides is the `list` one.

## Decisions entry

<!-- This ticket's entry. Read whole, here; the map (ENG-165) carries one line. -->

```decisions-entry
- [Is numbering a list's items written `Enum.WithIndex`?](issues/126-numbering-a-lists-items.md)
  — **numbering a list's items is `Enum.WithIndex`, and it gives the item first and its place
  second, counting from 0: `Enum.WithIndex(["a", "b"])` is `[("a", 0), ("b", 1)]`, and
  `List.WithIndex` is refused as an operation `List` does not have.** Elixir's name and
  behaviour, as ticket [124](issues/124-where-sort-by-lives.md) chose for `SortBy` and ticket
  [118](issues/118-the-list-and-map-rows-that-need-a-decision.md) for `Zip`, `Flatten`, `Insert`
  and `Update`. No OTP function answers in that order (`lists:enumerate/1` gives the place
  first, counting from 1), so the row is `generated`, a local function written into the module
  that calls it, as `List.Insert` is; its signature is
  `list<(T, int)> WithIndex<T>(list<T> xs)`. Raised 2026-12-03 by David after AoC 2026 Day 3
  numbered its rows with a helper; resolved the same day in one round of two questions. The
  row decided is the `list` one. Not asked: what `Enum.WithIndex` does over a map, and a second
  argument saying where the count starts. Not built —
  [ENG-1133](https://linear.app/davewil/issue/ENG-1133), which waits on `Enum` itself
  ([ENG-453](https://linear.app/davewil/issue/ENG-453)).
```
