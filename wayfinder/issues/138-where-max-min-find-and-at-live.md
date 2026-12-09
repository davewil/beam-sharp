# 138 — Do `At`, `Max`, `Min` and `Find` live under `Enum`, where Elixir puts them?

Type: grilling
Status: resolved 2026-12-09 — [ENG-1180](https://linear.app/davewil/issue/ENG-1180)
Raised 2026-12-09 while building the operations that can find nothing, which David approved from
[ticket 131](131-agents-writing-bsharp-head-to-head.md)'s results. Blocked by: —

## Why this is raised

[Ticket 96](96-standard-environment-breadth.md) Q3 made every operation that can find nothing a
pair, the plain form crashing and the `?` form ([ticket 108](108-the-second-forms-spelling.md))
returning `:nothing`, and listed them: `First`, `Last`, `At`, `Max`, `Min`, `Find`. Ticket 108's
text and STANDARD-ENVIRONMENT.md write them under `List`. Two later rules disagree for four of
the six:

- 96 Q2: operations take **Elixir's names**, PascalCased.
- 96 Q5, applied by [ticket 124](124-where-sort-by-lives.md) to `SortBy`: **one `Enum` over
  `list` and `map`**, with `List` holding what is specific to lists.

Elixir has `List.first` and `List.last`, and `Enum.at`, `Enum.max`, `Enum.min` and `Enum.find`.
So `List.First` and `List.Last` are settled under every rule and are built now. The other four
are where `SortBy` was before 124:

```csharp
public Order Latest(list<Order> os)
Latest(os) -> Enum.MaxBy(os, o => o.PlacedAt)

public option<Order> Overdue(list<Order> os, int today)
Overdue(os, today) -> Enum.?Find(os, o => o.DueBy < today)

public string Third(list<string> names)
Third(names) -> Enum.At(names, 2)
```

## Q1

**Are `At`, `Max`, `Min`, `MaxBy`, `MinBy` and `Find` spelled under `Enum`, each with its `?`
form, and refused under `List` as `List.SortBy` is?**

Under yes, each is a row on `bs_check:standard_table/0` keyed `{'Enum', Name, Arity, list}`, as
`Enum.SortBy` is, with its `?` row beside it; `check-reserved-qualifiers.sh` gains a refused
`List.Max` case; STANDARD-ENVIRONMENT.md and ticket 108's list are amended. `Enum.At` takes
Elixir's behaviour by 96 Q2: it counts from 0, as `Enum.WithIndex` and `List.Insert` do, and a
negative index counts from the end. Under no, all six stay under `List`, the table keys them
`{'List', …}`, and `Enum.SortBy` is the one sorting-or-searching operation under `Enum`.

**Answered 2026-12-09 (David): yes.**

## Decisions entry

```decisions-entry
- [Do `At`, `Max`, `Min` and `Find` live under `Enum`?](issues/138-where-max-min-find-and-at-live.md)
  — **yes: `Enum.At`, `Enum.Max`, `Enum.Min`, `Enum.MaxBy`, `Enum.MinBy` and `Enum.Find`, each
  with its `?` form, and each refused under `List` as `List.SortBy` is.** `List.First` and
  `List.Last` stay under `List`, where Elixir has them and where F88 built them. This amends
  ticket [96](issues/96-standard-environment-breadth.md)'s roster and ticket
  [108](issues/108-the-second-forms-spelling.md)'s list of spellings, which wrote all six under
  `List`, on the rule ticket [124](issues/124-where-sort-by-lives.md) applied to `SortBy`: 96
  Q2's Elixir names and 96 Q5's one `Enum`. `Enum.At` takes Elixir's behaviour by 96 Q2: it
  counts from 0, as `Enum.WithIndex` and `List.Insert` do, and a negative index counts from the
  end. Raised 2026-12-09 while building the operations that can find nothing, after ticket
  [131](issues/131-agents-writing-bsharp-head-to-head.md)'s agents hand-wrote them; resolved the
  same day by David in one round of one question. Unbuilt.
```
