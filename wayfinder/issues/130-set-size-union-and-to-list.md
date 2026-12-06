# 130 — `Set.Size`, `Set.ToList`, and `Set.Union`

Type: grilling
Status: resolved 2026-12-06 — [ENG-1144](https://linear.app/davewil/issue/ENG-1144). Raised and decided
2026-12-06 by David during the AoC 2026 five-language comparison review, when Days 4–6 showed three
places reaching through `Map` operations on a `set<T>` (`Map.Size`, `Map.Keys`, `Map.Merge`)
Blocked by: —

## Why this is raised

[Ticket 128](128-what-a-set-is.md) decided that `set<T>` is `map<T, list<none>>` (the map OTP's
`sets` builds) and shipped `Set.FromList` and `Set.Has` ([F83](../../compiler/features/F83-a-set.md)),
holding the rest of the `Set` roster until a program needed it.

Three of the AoC 2026 puzzles immediately needed three more operations on a set:

- **Day 4** counted unique `(slot, colour)` pairs and slots via `Map.Size(Set.FromList(...))`.
- **Day 5** deduplicated numbers via `Map.Keys(Set.FromList(numbers))` and grew the visited set via
  `Map.Merge(seen, Set.FromList(fresh))`.
- **Day 6** deduplicated wire ends and BFS frontier nodes via `Map.Keys(Set.FromList(...))`.

Each call compiled because a set is a map underneath, but forced comments explaining the
representation leak in three separate puzzle files.

## Decision

**Answered 2026-12-06 (David): add `Set.Size`, `Set.ToList`, and `Set.Union`.**

```csharp
module Grove

public int Count(set<(int, int)> trees)
Count(trees) -> Set.Size(trees)

public list<(int, int)> Listed(set<(int, int)> trees)
Listed(trees) -> Set.ToList(trees)

public set<(int, int)> Both(set<(int, int)> a, set<(int, int)> b)
Both(a, b) -> Set.Union(a, b)
```

Three rows added to `bs_check:declared_rows/0`, lowering directly to the same `erlang`/`maps`
functions that `Map.Size`, `Map.Keys`, and `Map.Merge` lower to (never `sets`, whose opaque
`sets:set()` type Dialyzer refuses against map specs, per F83):

- `{{'Set', 'Size', 1},   {erlang, map_size}, [1],    "int Size(set<term> s)"}`
- `{{'Set', 'ToList', 1}, {maps, keys},       [1],    "list<T> ToList<T>(set<T> s)"}`
- `{{'Set', 'Union', 2},  {maps, merge},      [1, 2], "set<T> Union<T>(set<T> a, set<T> b)"}`

Every row refuses a non-set map (such as `map<string, int>`) because its parameter type is `set<T>`
(`map<T, list<none>>`), while `Map` rows continue to accept a `set<T>` per ticket 128.

## Still held

From [ticket 128](128-what-a-set-is.md): intersection, difference, adding and removing one element,
a set literal, and whether a comprehension and `Enum` range over a set's elements.

## Decisions entry

<!-- This ticket's entry. Read whole, here; the map (ENG-165) carries one line. -->

```decisions-entry
- [Set.Size, Set.ToList, and Set.Union](issues/130-set-size-union-and-to-list.md)
  — **`Set` gains `Set.Size`, `Set.ToList`, and `Set.Union`, lowering to `erlang:map_size/1`,
  `maps:keys/1`, and `maps:merge/2` over `set<T>`.** Each row takes `set<T>` (refusing a general
  map) and stays off OTP's opaque `sets` module for Dialyzer compatibility (F83). Raised and
  decided 2026-12-06 by David from AoC 2026 Days 4–6 ([ENG-1144](https://linear.app/davewil/issue/ENG-1144),
  built as F84 / [ENG-1145](https://linear.app/davewil/issue/ENG-1145)). Still held: intersection,
  difference, add/remove one element, a literal, and ranging over a set's elements.
```
