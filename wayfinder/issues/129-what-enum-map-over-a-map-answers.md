# 129 — Does `Enum.Map` over a map answer a list?

Type: grilling
Status: resolved 2026-12-05 — [ENG-1141](https://linear.app/davewil/issue/ENG-1141). Raised 2026-12-05,
when David asked for an `Enum` row over a map
([ENG-453](https://linear.app/davewil/issue/ENG-453)); one round, one question
Blocked by: —

## Why this is raised

[Ticket 96](96-standard-environment-breadth.md) Q5 decided one `Enum` over `list` and `map`, the
row chosen by the argument's type, and showed it with one program:

```csharp
public int Stock(map<string, int> counts)
Stock(cs) -> Enum.Sum(Enum.Map(cs, (k, n) => n))      // maps:fold at compile time: cs is a map
```

That settles two things about `Enum.Map` over a map: its function takes the key and the value
as two parameters, and it compiles to a fold over the map. It does not say what the call
answers. The program sums the answer, and both readings sum: a list of what the function gave,
or a map from each key to it, if `Enum.Sum` over a map adds its values.

**No ticket decides it.** Searched 2026-12-05: `wayfinder/issues/` for `Enum.Map`, `over a map`
and `map fold`. The hits are ticket 96 Q5 and its roster, which lists `Map` and says the roster
*"follows Elixir's `Enum`"*; tickets [124](124-where-sort-by-lives.md) and
[126](126-numbering-a-lists-items.md) each record that their own row over a map was not asked.
`Map.Map` over entries, on 96's roster under `Map`, is `maps:map` and is not built.

## Round 1

One question.

**Q1. Is `Enum.Map` over a map a list of what its function gave?**

```csharp
module Stockroom

public list<int> Doubled(map<string, int> counts)
Doubled(counts) -> Enum.Map(counts, (sku, n) => n * 2)

public int Stock(map<string, int> counts)
Stock(counts) -> Enum.Sum(Enum.Map(counts, (sku, n) => n))

public list<string> Labels(map<string, int> counts)
Labels(counts) -> Enum.Map(counts, (sku, n) => sku)
```

**Under yes all three compile.** `Doubled` of `{ "nut" = 2, "bolt" = 5 }` is `[10, 4]`: one item
for each entry, in the order `Map.ToList` gives the entries. This is Elixir's answer, where
mapping over a map gives a list. `Enum.Sum` needs only a list's row, and the keys are gone
unless the function keeps them, as `Labels` does.

Compiler delta under yes:

- **The key gains the kind**, as ticket 96 Q5 and
  [ENG-453](https://linear.app/davewil/issue/ENG-453) describe: `bs_check:declared_rows/0`
  holds `{'Enum', 'Map', 2, list}` over `lists:map/2`, with the signature
  `list<R> Map<T, R>(list<T> xs, fn(T) -> R f)`, and `{'Enum', 'Map', 2, map}`, `generated`,
  with `list<R> Map<K, V, R>(map<K, V> m, fn(K, V) -> R f)`. `Enum.SortBy` and `Enum.WithIndex`
  become `list` rows.
- **The checker types the first argument, then picks the row.** A list picks the list's row
  and a map the map's, so the lambda's parameters are typed from the row that was picked. A
  value that may be either is refused naming both, as today. A kind with no row for that
  operation (a map handed to `Enum.SortBy`) is refused as an argument the operation does not
  accept, as today.
- **The checker's pick is carried to the emitter** in a note keyed by the call's position, as
  a protocol call's target is (F64). The generated function's name carries the kind,
  `bs@Enum@Map@2@map`.
- **One more row for the program to run**: `{'Enum', 'Sum', 1, list}` over `lists:sum/1`, with
  `List.Sum`'s signature.

**Under no, `Enum.Map` over a map is a map with the same keys**, `Doubled` is refused as
written and compiles returning `map<string, int>`, and `Labels` answers a
`map<string, string>`. Ticket 96's program then needs `Enum.Sum` over a map to add its values,
which is a second row over a map and a second thing to decide. The compiler delta is the same
except for the map row's signature, `map<K, R> Map<K, V, R>(map<K, V> m, fn(K, V) -> R f)`
over `maps:map/2`, and that added `Sum` row.

**Lean (Claude, 2026-12-05): yes.** Ticket 96 says the roster follows Elixir's `Enum`, and a
list is what the rest of `Enum` takes next: `Enum.Sum`, `Enum.SortBy` and `Enum.WithIndex`
each have a list's row and nothing else. A map with the same keys is what `Map.Map` on ticket
96's roster already names.

**Answered (David, 2026-12-05): yes, a list.**

## Held

`Enum.Sum` over a map, `Enum.SortBy` over a map and `Enum.WithIndex` over a map: none was
asked, and none is needed under a yes.

## Decisions entry

<!-- This ticket's entry. Read whole, here; the map (ENG-165) carries one line. -->

```decisions-entry
- [Does `Enum.Map` over a map answer a list?](issues/129-what-enum-map-over-a-map-answers.md)
  — **`Enum.Map` over a map answers a list of what its function gave, one item for each entry:
  `Enum.Map(counts, (sku, n) => n * 2)` over a `map<string, int>` is a `list<int>`.** Elixir's
  answer, as ticket [96](issues/96-standard-environment-breadth.md) Q5 said the roster follows.
  The function takes the key and the value as two parameters (ticket 96 Q5), and the items
  come in the order `Map.ToList` gives the entries. The row over a map is `generated`,
  `list<R> Map<K, V, R>(map<K, V> m, fn(K, V) -> R f)`; the row over a list is `lists:map/2`.
  The table's key gains the kind, the checker picks the row from the first argument's type,
  and its pick reaches the emitter by the call's position. `Enum.Sum` has a list's row,
  `lists:sum/1`. *Still held:* `Enum.Sum`, `Enum.SortBy` and `Enum.WithIndex` over a map, and
  a map with the same keys, which is `Map.Map` on ticket 96's roster.
```
