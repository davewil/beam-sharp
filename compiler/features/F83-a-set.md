# F83 — `set<T>`, `Set.FromList` and `Set.Has`

**Status**      **built 2026-12-05**, not closed — 18 tests in `set_tests`, 17 red on `e031564`
                and one control green before and after (a map to something else is still
                named a map). `check-reserved-qualifiers.sh` judges `Set` as it judges each
                qualifier, and reads one output more, what a set is called in a diagnostic;
                six red cases in its self-test
**Implements**  [ticket 128](../../wayfinder/issues/128-what-a-set-is.md) (`set<T>` is another
                way to write `map<T, list<none>>`; its operations are `Set.FromList` and
                `Set.Has`; `Set` is reserved). Decides nothing
**Closes**      [ENG-1132](https://linear.app/davewil/issue/ENG-1132)
**Depends on**  F33 (`map<K, V>`), F75 (a row declared as B# source, and the check on a value
                that can never be found), F32 (reserved qualifiers)
**Leaves**      what ticket 128 holds: union, intersection, difference, adding and removing
                an element, a literal, and whether a comprehension and `Enum` range over a
                set's elements

## Why this one now

Advent of Code 2026 Day 3 kept a grid's occupied positions in a `map<(int, int), bool>` whose
values meant nothing. David asked for the build on 2026-12-05 and ticket 128 decided the shape
that day.

## The program

```csharp
module Grove

public set<(int, int)> Trees(list<(int, int)> positions)
Trees(positions) -> Set.FromList(positions)

public bool Blocked(set<(int, int)> trees, (int, int) at)
Blocked(trees, at) -> Set.Has(trees, at)

public int Count(set<(int, int)> trees)
Count(trees) -> Map.Size(trees)

public list<(int, int)> Clear(list<(int, int)> path, list<(int, int)> positions)
Clear(path, positions) -> Unblocked(path, Trees(positions))

list<(int, int)> Unblocked(list<(int, int)> path, set<(int, int)> trees)
Unblocked(path, trees) -> List.Filter(path, at => Set.Has(trees, at) == false)
```

`bsc Grove Clear '[(0,0),(1,2),(2,2)]' '[(1,2),(3,4),(1,2)]'` prints `[(0, 0), (2, 2)]`. `Trees`
of the second list is the map OTP's `sets` builds, which `bsc` prints as it prints
any `map<K, V>` it returns, `#{{1,2} => [],{3,4} => []}`; `Count` of it is `2`. The program is
`examples/Grove/`.

`Set.Has(s, x)` compiles to `maps:is_key(X, S)` at the site. `Set.FromList(xs)` calls
`'bs@Set@FromList@1'`, a function written into the module:

```erlang
'bs@Set@FromList@1'(Xs) ->
    maps:from_keys(Xs, []).
```

## The rule

- **`set` is a prelude alias**, `set<T>` for `map<T, list<none>>`, in `bs_check:stratum_one/0`
  beside `option` and `result`. Ticket 128's delta wrote it as a clause of `resolve/3`; the
  alias gives the same type, and with it the refusal of a wrong number of type arguments and a
  `set<T>` over a function's own type variable, with no clause of their own.
- **Two rows**, declared as B# source: `set<T> FromList<T>(list<T> xs)`, `generated`, a function written into the calling module around `maps:from_keys/2`,
  and `bool Has(set<term> s, term x)` over `maps:is_key/2` with its arguments the other way
  round. `Set.Has` is checked as `Map.Has` is: a value that can never be one of the set's
  elements is refused (ticket 118 Q5).
- **Neither row calls `sets`.** Ticket 128 wrote the rows as `sets:from_list/1` and
  `sets:is_element/2`. OTP declares `sets:set()` opaque, and the emitter writes a set into a
  `-spec` as the map it is, so Dialyzer refused `examples/Grove`: `Trees` returned an opaque
  value where its spec said map, and with that mended `Unblocked` handed a map where
  `sets:is_element/2` wants the opaque one. `maps:from_keys(Xs, [])` builds the value
  `sets:from_list(Xs, [{version, 2}])` builds (`maps:from_keys/2` is in OTP from 24; the two values were compared on 28 and 29),
  and `maps:is_key/2`
  answers what `sets:is_element/2` answers over it. A set built here is still a set to Erlang
  code that calls `sets` on it.
- **`Set` is a reserved qualifier**, on `List`'s terms (ticket 96 Q6).
- **A set is a map**, so every `Map` row takes one, a `set<T>` goes where a
  `map<T, list<none>>` is declared and the other way round. One handed to Erlang is OTP's own
  set with nothing converted; one coming back from a foreign function is checked as any
  `map<K, V>` coming back is.
- **A diagnostic names the type `set<T>`.** `bs_types:to_string/1` prints a map whose every value
  is `[]` as a set, so the signature the compiler offers for a function returning one is a
  signature that compiles. The same holds where a missing clause or arm is proposed. An
  author who wrote `map<string, list<none>>` is shown `set<string>` too: the two are one
  type. A map that can hold no value at all, `map<string, none>`, is still printed as a map.

## What follows that nobody asked

`Enum.Map(trees, (at, e) => at)` compiles, because a set is a map and `Enum.Map` has a map's
row (F82): its function is handed each element and `[]`. Ticket 128 holds *"whether a
comprehension and `Enum` range over a set"*, which is the question of ranging over the elements
alone. Nothing here answers it, and nothing stops the call that follows from the two decisions
already made.

## The gate

`check-reserved-qualifiers.sh` gains `judge_set`: the five outputs every qualifier is judged
over, with `[Set.Has(Set.FromList(names), n) for n in ["b", "z"]]` of `["a", "b"]` as the value,
which must print `[:true, :false]`, and a sixth, a set returned where an `int` is declared, which
must be named `set<string>`. Its self-test holds six red cases: trunk before this feature;
a set asked through `sets`, which Dialyzer refuses; a `Set` written in B# and shipped; a `Has` that answers `:true` for anything; one that hands OTP
the set first; and the type named as the map it is.

## Scenarios

| Id | Given | Then |
|---|---|---|
| F83.1 | `Set.FromList(positions)` of `[(1,2),(3,4),(1,2)]`; of `[]` | the map from each element to `[]`, the repeated one once; the empty map |
| F83.2 | `Set.Has(Set.FromList(positions), at)` for an element in it; for one not; over an empty set; `names \|> Set.FromList() \|> Set.Has("b")` | `:true`; `:false`; `:false`; `:true` |
| F83.3 | `Map.Size(Set.FromList(names))` of `["a", "b", "a"]`; `Map.Keys` of the set of `["b", "a", "b"]` | `2`; `["a", "b"]` |
| F83.4 | a `set<string>` returned as `map<string, list<none>>` and the other way round; a `map<string, int>` returned as `set<string>`; a set built by Erlang handed to `Set.Has`; `bool Seen<T>(set<T> s, T x)` | both compile; refused; `:true`; compiles and answers |
| F83.5 | a set returned where `int` is declared; a `map<string, list<int>>` returned there | named `set<string>`, never `map<string`, and the offered signature is `public int \| set<string> Go(…)`; named a map |
| F83.11 | `Set.FromList([])` returned where `int` is declared; a function over `set<string> \| int` with a clause for `0` alone | named `set<none>`; the clause to add is proposed as `m: set<string>` |
| F83.6 | `Set.FromList(names)` returned as `set<int>`; `Set.Has(s, 1)` over a `set<string>`; a `map<string, int>` handed to `Set.Has`; an `int` handed to `Set.FromList` | refused, naming `set<string>`; refused: *"has Set.Has look for 1 in a collection whose keys are string"*; each refused as an argument the row does not accept |
| F83.7 | `set<int, int>` | refused: *"set takes 1 type argument, and got 2"* |
| F83.8 | `module Set`; `Set.Intersection(s, s)` *(was `Set.Union` before F84)* | refused as a reserved qualifier; *"`Set` has no operation of that name"*, with no import advice |
| F83.9 | a program calling both rows | its import chunk holds `maps:from_keys/2` (`maps:is_key/2` is an instruction and imports nothing), nothing from `sets` and no capitalised module; no `Set.beam` is written |
| F83.12 | a set built by `Set.FromList` handed to `sets:is_element/2`, `sets:size/1` and `sets:is_set/1` | each answers as for a set of its own |
| F83.10 | `examples/Grove`, whose functions return and take a set, under `spec-check.sh` | Dialyzer accepts every emitted `-spec` |
