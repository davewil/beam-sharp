# 128 — Is a `set<T>` the map OTP's `sets` builds?

Type: grilling
Status: resolved 2026-12-05 — [ENG-1140](https://linear.app/davewil/issue/ENG-1140). Raised 2026-12-05,
when David asked for `set<T>` to be built
([ENG-1132](https://linear.app/davewil/issue/ENG-1132)); two rounds of one question each
Blocked by: —

## Why this is raised

[Ticket 125](125-is-there-a-set.md) decided that B# has a `set<T>`, built from a list and asked
whether a value is in it. It left what `set<T>` resolves to undecided, and said the build waits
on that answer. Every other thing it held (the operations' names, the roster, a literal, a
comprehension, printing, a boundary, equality) reads differently under each answer here, so this
one is asked alone.

**No ticket decides it.** Searched 2026-12-05: `wayfinder/issues/` for `set<`, `Set.`, `sets:` and
`list<none>`. The only hits about a collection are ticket 125 and its issue.

Measured 2026-12-05 on the compiler at `1dd8496`, OTP 28:

| Written | What happens |
|---|---|
| `sets:from_list([3,1,2])` in Erlang | `#{1 => [],2 => [],3 => []}`, a map from each element to `[]` |
| `type Trees = map<(int, int), list<none>>` | compiles. The compiler prints the type as `map<(int, int), []>` |
| `Map.FromList([(x, []) for x in xs])` returned as `Trees` | compiles, and `bsc` prints `#{1 => [],2 => [],3 => []}` |
| `Map.Size`, `Map.Has`, `Map.Keys` of a `Trees` | compile and run |
| `Map.Put(s, (9, 9), [])` returned as `Trees` | compiles |
| `Map.Put(s, (9, 9), [1])` returned as `Trees` | refused: *"returns a value its signature does not declare"*, naming `map<(int, int), list<1>>` |
| a function over `Trees \| map<(int, int), string>` with a clause for each | refused: *"no clause head can tell `map<(int, int), []>` from `map<(int, int), string>`"* |

So the type OTP's set has is one an author can already write, and it holds nothing but a set:
the only value a `list<none>` has is `[]`. That closes the hole ticket 125 found in a map of
`true`, where a `false` could be put in.

## Round 1

One question.

**Q1. Does `Map.Size(trees)` compile when `trees` is a `set<(int, int)>`?**

```csharp
module Forest

public set<(int, int)> Trees(list<(int, int)> spots)
Trees(spots) -> Set.FromList(spots)

public bool Tree(set<(int, int)> trees, (int, int) p)
Tree(trees, p) -> Set.Has(trees, p)

public int Count(set<(int, int)> trees)
Count(trees) -> Map.Size(trees)
```

`Set.FromList` and `Set.Has` are ticket 125's own spelling, and the names are still held: a yes
or a no here does not choose them.

**Under yes, `set<T>` is another way to write `map<T, list<none>>`.** `Count` compiles. `Trees`
compiles to a call to `sets:from_list/1` and `Tree` to `sets:is_element/2`, each the OTP function
that already does it ([96](96-standard-environment-breadth.md) Q1). What follows from it:

- Every `Map` row takes a set: `Map.Size`, `Map.Keys`, `Map.Has`, and `Map.Put(trees, p, [])`,
  which adds an element.
- A set prints as the map it is, `#{(1, 2) => []}`, at the command line and in the REPL, until a
  later answer says otherwise.
- A map of empty lists built any other way is a set, and a `set<T>` handed to Erlang is what
  `sets` expects, with nothing converted either way.
- A diagnostic that names the type prints `map<(int, int), []>` unless the printer is taught the
  shorter spelling.

Compiler delta under yes:

- `bs_check:resolve/3` gains a clause for `{t_generic, set, [T]}`, resolving to
  `bs_types:map_dom(T, list(none))`, and its arity refusal, beside `list`'s and `map`'s.
- `'Set'` joins `bs_check:reserved_qualifiers/0`, and `check-reserved-qualifiers.sh` judges it.
- Two rows in `bs_check:declared_rows/0`, over `{sets, from_list}` and `{sets, is_element}` with
  its arguments the other way round, and a `sought_row/1` clause for the second
  ([118](118-the-list-and-map-rows-that-need-a-decision.md) Q5).
- `bs_types:to_string/1` prints a map whose values are `list<none>` as `set<T>`. This is the one
  piece that is new work in the algebra's printer.

**Under no, a set is a kind of value of its own, and `Count` is refused**: `Map.Size` is handed
an argument it does not accept. The value cannot be OTP's set, because that is the map above
and nothing at run time tells the two apart: the last row of the table is the compiler saying
so today. So a set would be a wrapped value, a tagged pair around the map, which `sets` and
every other Erlang function that takes a set does not accept. What follows from it:

- No `Map` row takes a set, and a set has only the operations `Set` gives it.
- A function over `set<T> | map<K, V>` can have a clause for each.
- A set crossing to Erlang, or coming back, is unwrapped and wrapped at the boundary.

Compiler delta under no (Claude's reading, since nothing decides the wrapped shape):

- A new part in `bs_types`, beside lists, maps and functions. Every function that enumerates
  the parts gains a clause, as each did for functions in F46.
- Every `Set` row is `generated`, around the unwrapping and the OTP call.
- A pattern or a guard that recognises the wrapper, a printer for it, and the boundary walk in
  both directions.

**Lean (Claude, 2026-12-05): yes.** The type already exists and already holds only a set, OTP's
own functions take it unchanged, and the build is a resolver clause, two rows and a printer
clause. The cost is that `Map` rows work on a set, which reads as a small surprise and takes
nothing away.

**Round 1 answered 2026-12-05 (David): Q1 yes.**

- **Q1.** `set<T>` is another way to write `map<T, list<none>>`, the map OTP's `sets` builds.
  `Map.Size(trees)` compiles, as every `Map` row does over a set.

Three of ticket 125's held questions are answered by that and need no asking. A set prints as
the map it is. One crosses a boundary as that map, with nothing converted. Two sets are equal
when the maps are.

## Round 2

One question, which Q1's yes makes askable.

**Q2. Are the two operations `Set.FromList` and `Set.Has`, the names `Map` uses?**

```csharp
Tree(spots, p) -> Set.Has(Set.FromList(spots), p)
```

Under yes that line compiles, and `Set.New` and `Set.Member` are refused as operations `Set`
does not have. `Map.FromList` and `Map.Has` are what F75 built, so one pair of names serves
both, and since a set is a map `Map.Has(trees, p)` already answers the same. Under no the names
are Elixir's `MapSet` ones, PascalCased as ticket 96 Q2 has the roster: `Set.New(spots)` and
`Set.Member(trees, p)`.

Compiler delta, either way: the two keys in `bs_check:declared_rows/0` and their signature
text. Nothing else changes with the names.

**Lean (Claude, 2026-12-05): yes.** A reader who knows `Map.FromList` and `Map.Has` has nothing
new to learn.

**Round 2 answered 2026-12-05 (David): Q2 yes.**

- **Q2.** The two operations are `Set.FromList` and `Set.Has`.

## Still held

From ticket 125, and not asked because no program needs them yet: the rest of the roster
(union, intersection, difference, adding and removing one element), a literal, and whether a
comprehension and `Enum` range over a set.

**`Enum.Map` over a set compiles today, though nobody decided it** (found 2026-12-05, written
here 2026-12-06). A set is a map, so the map's row takes it, and its function is handed the
element and then `[]`:

```csharp
module Grove

public list<int> Rows(set<(int, int)> trees)
Rows(trees) -> Enum.Map(trees, (at, e) => Row(at))

int Row((int, int) at)
Row((r, c)) -> r
```

`Rows` of the set of `(1, 2)` and `(3, 4)` answers `[1, 3]`. The second parameter, `e`, is
always `[]`. The question held above is still open, and until it is asked this is what an
author gets. Deciding that `Enum` ranges over a set's elements means a row keyed by a third
kind, `set`, in `bs_check:declared_rows/0`, with the signature
`list<U> Map<T, U>(set<T> xs, fn(T) -> U f)`, picked ahead of the map's row when the argument is
a `map<T, list<none>>`; the two-parameter lambda above would then be refused. Deciding that it
does not means refusing a set at every `Enum` row, in words that name `Map.Keys`.

## Decisions entry

<!-- This ticket's entry. Read whole, here; the map (ENG-165) carries one line. -->

```decisions-entry
- [Is a `set<T>` the map OTP's `sets` builds?](issues/128-what-a-set-is.md)
  — **`set<T>` is another way to write `map<T, list<none>>`, the map from each element to `[]`
  that OTP's `sets` builds, and its two operations are `Set.FromList` and `Set.Has`.** So
  `Map.Size(trees)` compiles over a set, as every `Map` row does; a set prints as that map,
  crosses a boundary as it with nothing converted, and two are equal when the maps are. Only
  `[]` is a `list<none>`, so the type holds nothing but a set. `Set.FromList` is
  `sets:from_list/1` and `Set.Has` is `sets:is_element/2` with its arguments the other way
  round; `Set` is reserved (ticket [96](issues/96-standard-environment-breadth.md) Q6). Raised
  2026-12-05 when David asked for the build ticket [125](issues/125-is-there-a-set.md) held;
  resolved the same day in two rounds of one question each. Still held, because no program
  needs them: union, intersection, difference, adding and removing an element, a literal, and
  whether a comprehension and `Enum` range over a set. Built as F83, 2026-12-05 —
  [ENG-1132](https://linear.app/davewil/issue/ENG-1132). *As built, neither row calls `sets`:*
  `Set.FromList` is `maps:from_keys(Xs, [])` and `Set.Has` is `maps:is_key/2`, the same value
  and the same answer. `sets:set()` is an opaque type, so Dialyzer refused the emitted
  `-spec`s of `examples/Grove`, which say map where `sets` says its own type.
```
