# 125 — Is there a `set<T>`?

Type: grilling
Status: resolved 2026-12-03 — [ENG-1134](https://linear.app/davewil/issue/ENG-1134). Raised 2026-12-03 by David,
after AoC 2026 Day 3 kept its positions in a map of `true`
([ENG-1132](https://linear.app/davewil/issue/ENG-1132)); one round, one question
Blocked by: —

## Why this is raised

[Day 3](../../aoc/2026/Day03/day03.bs) asks one thing of a collection, many times: is this
position one of the trees? It keeps the positions as the keys of a map and never reads a value.

```csharp
private map<(int, int), bool> Trees(list<string> rows)
Trees(rows) -> Map.FromList([((r, c), true) for (r, c) in Spots(rows)])

private bool Below(map<(int, int), bool> trees, (int, int, int) edge)
Below(trees, (r, a, b)) -> Map.Has(trees, (r + b - a, a)) and Map.Has(trees, (r + b - a, b))
```

The type says `bool`, and every `true` is filler.

**No ticket decides whether B# has a set.** Searched 2026-12-03:

- `wayfinder/issues/`, `LANGUAGE.md`, `CONTEXT.md`, `STANDARD-ENVIRONMENT.md` and
  `compiler/features/` for `set<`, `Set.`, `MapSet`, `sets:`, `ordsets`, `gb_sets` and `HashSet`;
- every ticket for the word `Set`, and tickets [00](00-charting-decisions.md),
  [48](48-a-map-type-in-the-prelude.md), [96](96-standard-environment-breadth.md) and
  [99](99-protocols-revisited.md) for "set" and "sets" in prose;
- Linear's project for `MapSet` and `set<`.

No hit is a decision about a collection. The hits are the type system's own word (a set of
values, a field set, a closed set) and the verb; Elm's port whitelist, which tickets
[18](18-boundary-defence.md), [20](20-untheorised-term-shapes.md) and
[21](21-escape-hatch-precedents.md) quote as rejecting `Set`; and `ordsets` inside the
compiler's own type algebra (F51). Ticket 96's roster names no set; the nearest it has is `Uniq`.

Measured on the compiler trunk has at `74e0339` (its source last changed at `e2da295`), OTP 28:

| Written | The compiler says |
|---|---|
| `set<int>` as a type | *"no type named set takes a type argument"*, naming `list<T>`, `option<T>` and `result<T, E>` |
| `Set.Has(Set.FromList(xs), 1)` | *"Set is called but never imported"*. `Set` is not reserved, so it is read as a module of the author's |

## What an author can write today

Three ways, each run on that build.

**A list.** The positions as a `list<(int, int)>`, asked with `List.Contains`. It gives both of
Day 3's answers. Part two takes 2.3 seconds where the map takes 0.2 (the real input, compile
included).

**The author's own module called `Set`.**

```csharp
module Set

type Set<T> = map<T, bool>

public Set<T> FromList<T>(list<T> xs)
FromList(xs) -> Map.FromList([(x, true) for x in xs])

public bool Has<T>(Set<T> s, T x)
Has(s, x) -> Map.Has(s, x)
```

From another module with `using Set`, `Set.Has(Set.FromList(xs), (1, 2))` compiles and runs, and
`Set<(int, int)>` is a type there. It is a map under another name:

```csharp
private Set<(int, int)> Spoiled(Set<(int, int)> s)
Spoiled(s) -> Map.Put(s, (9, 9), false)
```

That compiles, and `Set.Has` then answers `:true` for `(9, 9)`.

**OTP's `sets` through `using`.** On OTP 28 `sets:from_list/1` builds a map from each element to
`[]`.

```csharp
using :sets {
    map<term, term> from_list(list<(int, int)> xs)
    bool is_element((int, int) x, map<term, term> s)
}
```

Declared like this, or with `term` for the set, it compiles and runs, and the element type is
gone. Declared as the map it is, `map<(int, int), list<int>>`, it is refused:
*":sets.from_list returns `map<(int, int), list<int>>`, which one guard cannot decide"*, because
*"a foreign return may promise only what one guard checks in O(1)"*.

So the list carries its element type and is slow to ask. The other two are fast to ask: one
lets a `false` in, and the other loses the element type.

## Round 1

One question. Everything else about a set exists only under a yes to it, so it is held below and
not asked beside it.

**Q1. Is there a `set<T>`, built from a list and asked whether a value is in it?**

```csharp
private set<(int, int)> Trees(list<string> rows)
Trees(rows) -> Set.FromList(Spots(rows))

private bool Below(set<(int, int)> trees, (int, int, int) edge)
Below(trees, (r, a, b)) -> Set.Has(trees, (r + b - a, a)) and Set.Has(trees, (r + b - a, b))
```

Under yes this compiles. `Set.FromList` is `sets:from_list/1`, and `Set.Has` is
`sets:is_element/2` with its arguments the other way round: each is the OTP function that
already does it ([96](96-standard-environment-breadth.md) Q1). The two names are `Map`'s,
`Map.FromList` and `Map.Has`, which F75 built. Elixir's `MapSet` says `new` and `member?`. Which
pair it is is held with the rest of the roster, and a yes here does not choose.

Under no both functions are refused as they are today, and Day 3 stays a map of `true`.

Compiler delta under yes:

- `bs_check:resolve/3` gains a clause for `{t_generic, set, [T]}` and its arity refusal, beside
  `list`'s and `map`'s.
- `'Set'` joins `bs_check:reserved_qualifiers/0`, so an author's module called `Set` stops
  compiling (96 Q6). The module above is one, and it compiles today.
  `check-reserved-qualifiers.sh` gains a line for `Set`.
- Two rows in `bs_check:declared_rows/0`:
  `{{'Set', 'FromList', 1}, {sets, from_list}, [1], "set<T> FromList<T>(list<T> xs)"}` and
  `{{'Set', 'Has', 2}, {sets, is_element}, [2, 1], "bool Has(set<term> s, term x)"}`. `Has` also
  gets a `sought_row/1` clause, so a value the set cannot hold is refused
  ([118](118-the-list-and-map-rows-that-need-a-decision.md) Q5).
- **What the new `resolve/3` clause resolves to is the first question held, and this delta is
  incomplete until it is answered.** Read as OTP 28's own shape, a map from each element to
  `[]`, it is a type the algebra already writes: `bs_types:map_dom(int, nil())` builds, and it is
  below `map<int, list<int>>` and not above it (measured). Under that reading the clause is one
  line, and the type it makes is one the checker and the emitter already carry. Read as a part
  of its own in the algebra, beside lists, maps and functions, every site that enumerates the
  parts gains one, as each did for functions in F46.

**Lean (Claude, 2026-12-03): yes.** Neither fast way an author has today gives a set that
carries its element type and holds nothing else, and only the compiler can give one: a standard
row's signature is the compiler's own, as `Map.FromList`'s row returns `map<K, V>` today, where
a `using` line's return has to pass one guard. Under the map reading the cost is one clause and
two rows. The cost that is certain is the reserved word, and a second round for what is held. A
yes decides that B# has a set; it does not build one, and
[ENG-1132](https://linear.app/davewil/issue/ENG-1132) stays where it is until a program needs
it. One part of this lean is a guess and not a measurement: that later puzzles will ask *"have I
been here"* often enough for the map of `true` to be written again.

**Held, because each exists only under a yes:**

- What a set is. OTP's `sets` as it stands on OTP 28 is a map from each element to `[]`. Is
  `set<T>` that map under a name, so that `Map.Size` takes one, or a type `Map`'s operations
  cannot reach?
- The two operations' spelling, `FromList` and `Has` as `Map` has them or `New` and `Member` as
  Elixir's `MapSet` has them, and the rest of the roster: adding a value and removing one, the
  size, the values as a list, union, intersection, difference, and whether one set is inside
  another.
- A literal.
- Whether a comprehension draws from one (`for p in trees`), and whether `Enum` ranges over one.
  96 Q5 called `list` and `map` *"a closed set the compiler owns"*.
- How one prints. Through `using` today, `bsc` prints `#{{1,2} => [],{3,4} => []}`.
- How one crosses a boundary: `ValidateAs<set<T>>`, a `using` signature that returns one, and
  JSON.
- Equality, and a set as a map's key. On OTP 28 two sets built in different orders are equal:
  `sets:from_list([1,2,3]) == sets:from_list([3,2,1])` is `true` (measured).

**Answered 2026-12-03 (David): Q1 yes.** The lean put to him was yes, and it was in this file
under the question when he answered. His words were *"Yes to all three"*, given once to this
question and to the two in [126](126-numbering-a-lists-items.md).

- **Q1.** B# has a `set<T>`, built from a list and asked whether a value is in it.

The answer does not choose what was held, and none of it is asked here. `Set.FromList` and
`Set.Has` are the names the program used, and not names this ticket decided. What `set<T>`
resolves to is not decided either, so the delta above is still incomplete: a build needs that
answered first, by a ticket. Nothing is built, and
[ENG-1132](https://linear.app/davewil/issue/ENG-1132) waits for a program that needs it.

## Decisions entry

<!-- This ticket's entry. Read whole, here; the map (ENG-165) carries one line. -->

```decisions-entry
- [Is there a `set<T>`?](issues/125-is-there-a-set.md)
  — **B# has a `set<T>`, built from a list and asked whether a value is in it.** Raised
  2026-12-03 by David after AoC 2026 Day 3 kept its positions in a `map<(int, int), bool>` of
  `true`; resolved the same day in one round of one question. An author has three ways today,
  and none gives a set that carries its element type, holds nothing else and is fast to ask: a
  list with `List.Contains` is slow, their own `Set` module over `map<T, bool>` lets a `false`
  in, and OTP's `sets` through `using` loses the element type at the boundary. Not decided,
  because each exists only under this yes and none was asked: what `set<T>` resolves to (OTP
  28's set is a map from each element to `[]`, a type the algebra already writes), the two
  operations' names and the rest of the roster, a literal, whether a comprehension and `Enum`
  range over one, how one prints, how one crosses a boundary, and equality. Whatever qualifier
  holds its operations becomes reserved (ticket
  [96](issues/96-standard-environment-breadth.md) Q6); the program wrote `Set`, and an author's
  module of that name would stop compiling. Not built —
  [ENG-1132](https://linear.app/davewil/issue/ENG-1132), which needs the first of those
  answered by a ticket before any build.
```
