# 124 — Is sorting by a key written `Enum.SortBy`?

Type: grilling
Status: open — [ENG-1121](https://linear.app/davewil/issue/ENG-1121). Raised 2026-12-03 ahead of
building `SortBy` ([ENG-453](https://linear.app/davewil/issue/ENG-453), in part); round 1 asked,
two questions

## Why this is raised

The build's brief (2026-12-02) names sorting a list by a key as a row the Advent of Code 2026
programs need. The row was not built, because
[96](96-standard-environment-breadth.md) names its qualifier twice and differently:

- Q1's program and Q2's both write `List.SortBy`, Q2 saying *"Under yes this is the spelling"*,
  and the decisions entry reads *"`List.SortBy` is `lists:sort/2`"*.
- Q5, answered in round 2 the same day, put one `Enum` over `list` and `map`, *"with `List` and
  `Map` holding only what is specific to each"*. ENG-453, the feature that came of Q5, lists
  `SortBy` in `Enum`'s roster.

F62 then built `List.Sort` under `List`, and David called it done on 2026-10-04. A build that
picked a qualifier for `SortBy` would be making the decision.

Measured on F76's build, OTP 28: both spellings are refused. `List.SortBy(os, o => o.Total)` is
*"`List` has no operation of that name"*, and `Enum.SortBy(os, o => o.Total)` is *"Enum is called
but never imported"*.

## Round 1

The two questions are independent.

**Q1. Is sorting by a key `Enum.SortBy`, with `List.SortBy` refused?**

```csharp
record Order { Id: string, Total: int }

public list<Order> Cheapest(list<Order> os)
Cheapest(os) -> Enum.SortBy(os, o => o.Total)
```

Under yes this compiles, to `lists:sort/2` over a comparison of the two keys (96 Q1), and
`List.SortBy(os, o => o.Total)` stays refused as an operation `List` does not have. `List.Sort`
stays where F62 put it. Under no the program is written `List.SortBy(os, o => o.Total)`, beside
`List.Sort`, and this build adds no `Enum`.

Compiler delta under yes: `'Enum'` joins `bs_check:reserved_qualifiers/0`, so a user's module
called `Enum` stops compiling (96 Q6). The row is keyed by its argument's kind,
`{'Enum', 'SortBy', 2, list}`, which is ENG-453's delta: `standard_table/0`'s key changes shape,
`reserved_table/0` and `standard_target/1` read it, and the checker picks the row after typing
the first argument. An argument typed `list<T> | map<K, V>` is refused, naming both kinds.
`check-reserved-qualifiers.sh` gains one line for `Enum`.

Compiler delta under no: one row in `bs_check:declared_rows/0`, `{'List', 'SortBy', 2}`,
generated, with the signature `list<T> SortBy<T, K>(list<T> xs, fn(T) -> K key)`. That signature
compiles today as a user's own function. Nothing else changes.

**Q2. Do elements with the same key keep the order they came in?**

```csharp
public list<Order> Cheapest(list<Order> os)
Cheapest(os) -> Enum.SortBy(os, o => o.Total)

// Cheapest of a(5), b(3), c(5)
```

Under yes the answer is always `b, a, c`: the sort is stable, as Elixir's `Enum.sort_by` is
(measured, Elixir 1.20.4), and the row compares keys with `=<`, under which `lists:sort/2` keeps
equal elements in order (measured). Under no the order of `a` and `c` is not promised, and no
test pins it; `lists:sort/2` under `<` answers `b, c, a`.

Compiler delta: none either way. Under yes, one test and one sentence in LANGUAGE.md.

**Held, because they exist only under a yes to Q1:** what the key function receives when the
collection is a map (ENG-453's example writes `Enum.Map(cs, (k, n) => n)`, two parameters), and
what `Enum.SortBy` over a map returns.

## Decisions entry

<!-- Written when the ticket resolves. -->
