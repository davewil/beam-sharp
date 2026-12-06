# F84 — `Set.Size`, `Set.ToList`, and `Set.Union`

**Status**      **built 2026-12-06**, not closed — tests in `set_tests` (red before
                implementation, green after); `check-reserved-qualifiers.sh` exercises
                `Set.Size`, `Set.ToList`, and `Set.Union` in `judge_set`
**Implements**  [ticket 130](../../wayfinder/issues/130-set-size-union-and-to-list.md) (`Set`
                gains `Set.Size`, `Set.ToList`, and `Set.Union` over `set<T>`, lowering to
                `erlang:map_size/1`, `maps:keys/1`, and `maps:merge/2`). Decides nothing
**Closes**      [ENG-1145](https://linear.app/davewil/issue/ENG-1145)
**Depends on**  F83 (`set<T>`, `Set.FromList`, `Set.Has`), F75 (`Map` rows), F32 (reserved qualifiers)
**Leaves**      what ticket 128 and ticket 130 hold: intersection, difference, adding and removing
                one element, a literal, and whether a comprehension and `Enum` range over a set's
                elements

## Why this one now

AoC 2026 Days 4, 5, and 6 needed to count a set's elements (`Day 4`), read a set back as a list
(`Day 5`, `Day 6`), and merge two sets (`Day 5`). Because `set<T>` is `map<T, list<none>>`, each
called `Map.Size`, `Map.Keys`, and `Map.Merge` directly — leaking the underlying representation
and forcing comments in three puzzle files. David decided on 2026-12-06 to add `Set.Size`,
`Set.ToList`, and `Set.Union` ([ticket 130](../../wayfinder/issues/130-set-size-union-and-to-list.md)).

## The program

```csharp
module Grove

public set<(int, int)> Trees(list<(int, int)> positions)
Trees(positions) -> Set.FromList(positions)

public bool Blocked(set<(int, int)> trees, (int, int) at)
Blocked(trees, at) -> Set.Has(trees, at)

public int Count(set<(int, int)> trees)
Count(trees) -> Set.Size(trees)

public list<(int, int)> Listed(set<(int, int)> trees)
Listed(trees) -> Set.ToList(trees)

public set<(int, int)> Both(set<(int, int)> a, set<(int, int)> b)
Both(a, b) -> Set.Union(a, b)
```

`Set.Size(s)` compiles to `erlang:map_size(S)`, `Set.ToList(s)` to `maps:keys(S)`, and
`Set.Union(a, b)` to `maps:merge(A, B)` — all directly at the call site, with no call into OTP's
opaque `sets` module (per F83).

## The rule

Three rows in `bs_check:declared_rows/0`:

- `int Size(set<term> s)` → `{erlang, map_size}` `[1]`
- `list<T> ToList<T>(set<T> s)` → `{maps, keys}` `[1]`
- `set<T> Union<T>(set<T> a, set<T> b)` → `{maps, merge}` `[1, 2]`

Each row expects a `set<T>` (`map<T, list<none>>`), so a general map such as `map<string, int>` is
refused as an argument the row does not accept. `Set.ToList` preserves the element type `T`, and
`Set.Union` joins two sets' element types as `set<T>` (a union of `set<int>` and `set<string>`
returns `set<int | string>`, matching `Map.Merge`).

## The gate

`check-reserved-qualifiers.sh`'s `judge_set` runs `Set.Union(Set.FromList(names), Set.FromList(["b", "c"]))`
of `["a", "b"]`, checks `[Set.Has(s, n) for n in ["b", "z"]]`, `Set.Size(s)`, and
`List.Sort(Set.ToList(s))`, requires `([:true, :false], 3, ["a", "b", "c"])`, and checks that the
compiled beam imports `maps:from_keys/2`, `maps:merge/2`, and `maps:keys/1` with nothing from
`sets`.

## Scenarios

| Id | Given | Then |
|---|---|---|
| F84.1 | `Set.Size(Set.FromList(names))` of `["a", "b", "a"]`; of `[]` | `2`; `0` |
| F84.2 | `List.Sort(Set.ToList(Set.FromList(names)))` of `["b", "a", "b"]`; `Set.ToList(Set.FromList([]))` | `["a", "b"]`; `[]` |
| F84.3 | `List.Sort(Set.ToList(Set.Union(Set.FromList(a), Set.FromList(b))))` of `["a", "b"]` and `["b", "c"]`; piped `a \|> Set.FromList() \|> Set.Union(Set.FromList(b)) \|> Set.Size()` | `["a", "b", "c"]`; `3` |
| F84.4 | `Set.ToList(Set.FromList(names))` returned as `list<int>`; `Set.Union(Set.FromList(names), Set.FromList(nums))` returned as `set<string>` | refused, naming `[string, ..]`; refused, naming `set<int \| string>` |
| F84.5 | a `map<string, int>` handed to `Set.Size`, `Set.ToList`, or `Set.Union` | each refused as an argument the row does not accept |
| F84.6 | a program calling `Set.FromList`, `Set.Has`, `Set.Size`, `Set.ToList`, `Set.Union` | imports `maps:from_keys/2`, `maps:keys/1`, `maps:merge/2`, nothing from `sets`, no `Set.beam` |
| F84.7 | `examples/Grove` using `Set.Size`, `Set.ToList`, `Set.Union` under `spec-check.sh` | Dialyzer accepts every emitted `-spec` |
