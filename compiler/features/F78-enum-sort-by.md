# F78 — `Enum.SortBy` over a list

**Status**      **built 2026-12-03**, not closed — 24 tests in `enum_rows_tests`, 20 red on
                `2528d7d` and four controls green before and after.
                `check-reserved-qualifiers.sh` judges `Enum` beside `String` and `Int` and
                reads one output more for it, what an argument that may be a list or a map
                prints; seen red on `2528d7d` over five of the six outputs (the sixth, a
                user's own `Shop.Text.Enum`, is the control), with four red cases over `Enum`
                in its self-test and one green beside them
**Implements**  [ticket 124](../../wayfinder/issues/124-where-sort-by-lives.md) (sorting by a
                key is `Enum.SortBy`, stable, and `List.SortBy` is refused),
                [ticket 96](../../wayfinder/issues/96-standard-environment-breadth.md) Q5 (one
                `Enum`, the row chosen by the argument's type; a `list | map` argument is
                refused, naming the two) and Q6 (the qualifier is reserved). Decides nothing
**Closes**      [ENG-453](https://linear.app/davewil/issue/ENG-453) **in part**: one row of
                the roster, over a list, and the reservation of `Enum`
**Depends on**  F75 (a row's signature as B# source, a `generated` row written from Erlang
                text), F45 (a polymorphic callee's arguments), F62 (the row table), F32 (the
                reservation and its three refusals)
**Leaves**      Every row over a `map`, and with the first of them the kind in the table's
                key (see *What was not built*; F82 built both since). The rest of ENG-453's
                roster, of which F82 built `Map` and `Sum`: `Filter`,
                `Reduce`/`Fold`, `Count`, `Any`, `All`, `Find`, `Take`, `Drop`,
                `FlatMap`, `GroupBy`, `Uniq`, `Zip`, `Partition`, `Max`, `Min`, `Join`,
                `ToList`. `Enum.WithIndex`
                ([ticket 126](../../wayfinder/issues/126-numbering-a-lists-items.md))

## Why this one now

David's rule for the Advent of Code 2026 programs (2026-12-02) is to fill a gap when a program
needs it, and one of them sorts by a key. Ticket 96 wrote that as `List.SortBy` in its programs
and put one `Enum` over `list` and `map` in its Q5. Ticket 124 asked which, on 2026-12-03, and
David answered `Enum.SortBy`, stable. No other row of `Enum` has been asked for, so none is
built.

## The program

```csharp
module Standings

public list<(string, int)> Table(list<(string, int)> results)
Table(results) -> Enum.SortBy(results, Rank)

int Rank((string, int) result)
Rank((team, points)) -> 0 - points

public list<string> Names(list<(string, int)> results)
Names(results) -> [team for (team, points) in Table(results)]
```

`bsc Standings Table '[("Rovers", 7), ("United", 9), ("Albion", 7), ("City", 4)]'` prints
`[("United", 9), ("Rovers", 7), ("Albion", 7), ("City", 4)]`. `Rovers` and `Albion` are level on
seven points and `Rovers` came first, so it stays first. The program is `examples/Standings/`.

`Table` compiles to a call to `'bs@Enum@SortBy@2@list'`, a function written into the module:

```erlang
'bs@Enum@SortBy@2@list'(Xs, Key) ->
    [X || {_, X} <- lists:keysort(1, [{Key(X), X} || X <- Xs])].
```

No `Enum.beam` ships and no `using` line is written.

## The rule

- **One row, declared as B# source** in `bs_check:declared_rows/0`: `{'Enum', 'SortBy', 2, list}` (the kind joined the key in F82),
  `generated`, with the signature `list<T> SortBy<T, K>(list<T> xs, fn(T) -> K key)`.
- **The elements come back ordered by their keys, smallest first**, as the BEAM orders any two
  terms. The answer is a list of the same elements, so its type is the argument's.
- **The sort is stable** (ticket 124). Emitted as a Schwartzian transform over `lists:keysort/2`,
  which evaluates `Key` once per element ($O(N)$ instead of $O(N \log N)$) and keeps equal-key
  elements in the order they came in.
- **The key function is handed one element**, so `o => o.Total` needs no annotation, and a
  named function serves as well as a lambda. One whose parameter is another type is refused as
  arguments that disagree about `T`.
- **The row is `generated` because no OTP function sorts by a key.** The function is written
  into the module that calls it, as `List.Insert` and `Int.FromString` are.
- **An argument that may be a list or a map, and nothing else, is refused naming both** (ticket
  96 Q5): *"hands Enum.SortBy a collection that may be a list or a map"*. `Enum` chooses a
  list's operation or a map's when the program is compiled, and such a value has neither. The
  refusal replaces everything the row would otherwise say about the call, which it says against
  a list's signature, and keeps whatever typing the arguments themselves raised. So a second
  argument that is no function is not reported until the first is one kind. The refusal does
  not advise making the argument a map: a map is refused too, having no row.
- **"And nothing else" is this feature's reading.** A third member, as in
  `list<int> | map<string, int> | :nothing`, gets the row's ordinary refusal, which lists
  `:nothing | map<string, int>` as what is not covered. Ticket 96 Q5 speaks only of
  `list<T> | map<K, V>`.
- **Anything else that is no list is refused in the words every row uses**, as an argument the
  row does not accept: a `map`, an `int`, a `term`, and "one or many", `list<Order> | Order`. A
  record is not a `map<K, V>` here, and `term` is more than the two kinds.
- **`Enum` is reserved on the terms `List` took** (ticket 96 Q6, ticket 67 Q6). It joined
  `bs_check:reserved_qualifiers/0`: `module Enum` is refused, `module Shop.Collections.Enum`
  compiles, and under `using Shop.Collections` a call written `Enum.SortBy(...)` is refused as
  meaning two things, with `Shop.Collections.Enum.SortBy(...)` printed as what to write. An
  operation `Enum` lacks is refused by name, never as a missing import.
- **`List.SortBy` stays refused**, as an operation `List` does not have (ticket 124).

## What was not built

**Built since, by [F82](F82-enum-map-over-a-list-and-a-map.md) on 2026-12-05**: the first row
over a map is `Enum.Map`, and with it the key gained the kind, so this row is
`{'Enum', 'SortBy', 2, list}` and its function `bs@Enum@SortBy@2@list`. What follows is the
record of why it was left until then.

ENG-453's delta, from ticket 96 Q5, is that *"the signature table's key gains the argument's
kind, `{Enum, Map, 2, list}` and `{Enum, Map, 2, map}`, and the checker picks the row after typing
the first argument"*. Ticket 124's Q1 wrote the same for this row: *"The row is keyed by its
argument's kind, `{'Enum', 'SortBy', 2, list}`"*. The key here is `{'Enum', 'SortBy', 2}`, as
every other row's is, and nothing is picked: one kind has a row. This departs from both. David
kept it on 2026-12-04, in the words *"plain until required"*: the kind joins the key when the
first row over a map is built.

That is the simpler of two builds, taken because no program can tell them apart while only a
list has a row. No test and no mutant of the kinded key could be written that the plain key
fails. What is observable of Q5 today is built: the argument of two kinds is refused, naming
both.

The first row over a `map` needs three things, and they are recorded on ENG-453:

- **The kind in the key and in the generated function's name.** Two rows of one name and arity
  would otherwise both be `bs@Enum@SortBy@2`.
- **The first argument typed before the row is chosen.** Today the row's signature is what
  gives a lambda its parameter type, and the row is known from the name alone.
- **The checker's choice carried to the emitter**, which sees no types. The call's line is not
  enough to carry it by: `Enum.Sum(Enum.Map(cs, (k, n) => n))` is two calls on one line, one
  over a map and one over a list.

What `Enum.SortBy` over a map means was not asked (ticket 124): what the key function receives,
and what the sort returns.

## The gate

`check-reserved-qualifiers.sh` judges `Enum` with `judge_qualifier`, the function it judges
`String` and `Int` with, over the same five outputs. The probe is
`Enum.SortBy(xs, x => x % 2)` of `[5,3,2,6,1,4]`, three even and three odd, so the keys tie and
the value is `[2, 6, 4, 5, 3, 1]` only from a stable sort. The beam must import `lists:keysort/2`.

`judge_enum` reads a sixth output: a module whose argument is `list<int> | map<string, int>`,
which must be refused in words that hold *"may be a list or a map"*.

Two mutants were built, and each printed exactly its self-test stub's line:

| Mutant | The gate printed | Tests red |
|---|---|---|
| the keys compared with `<` | the value `[4, 6, 2, 1, 3, 5]` | F78.2's two |
| no check for two kinds | the row's ordinary refusal, *"hands Enum.SortBy an argument it does not accept"* | F78.5 |

Each of the 38 module directories under `examples/` was compiled by this compiler and by
`2528d7d`'s. The 33 modules both emit are the same as `.abstr`, once the checkout's path is taken
out of the `file` attribute, and the directories that do not compile alone print the same
diagnostics. `Standings` is the one difference. So splitting a call's own diagnostics from its
arguments' moved no other call in the corpus.

## Findings

- **A list behind a recursive alias is refused, by every polymorphic row.** With
  `type Nest = list<Nest>`, `Enum.SortBy(n, x => 1)` is refused as an argument the row does not
  accept, and so is `List.Reverse(n)` on `2528d7d`. That is older than this row and is
  [ENG-1137](https://linear.app/davewil/issue/ENG-1137). A test for it was drafted here and
  taken out.
- **An argument of two kinds is refused once when the key function is itself well typed.**
  *Since F82 it is refused once whatever the other arguments are: they are not typed, since
  neither kind's row is there to type them. What follows is how it stood before.* A
  lambda that fits a list's element, a named function, and a call whose declared return type is
  another list each print the one refusal. A key expression that is wrong in itself prints its
  own error beside it: a call to a function nobody declared, and a lambda of two parameters,
  `(k, v) => v`, which is *"a lambda … has no arrow to take its type from"* as it is under
  `List.Map` (measured).
- **The words of the refusal are this feature's.** Ticket 96 Q5 says the argument is *"refused,
  naming the two"* and gives no text.
- **Reserving `Enum` changes what an unbuilt `Enum.` call prints.** On `2528d7d`
  `Enum.SortBy(xs, f)` was refused as *"Enum is called but never imported: add `using Enum`"*,
  advice that could not work. `Enum.Map(xs, f)` is now refused as an operation `Enum` does not
  have, which is true of it.
- **Thirty stages of `|> Enum.SortBy(x => x)` compile**, so the first argument is typed once at
  each stage and not once per check made of it.

## Scenarios

| Id | Given | Then |
|---|---|---|
| F78.1 | `Enum.SortBy(xs, x => x * x)` of `[3,-1,2]`; `x => 0 - x` of `[1,3,2]`; of `[]`; of `[7]` | `[-1, 2, 3]`; `[3, 2, 1]`; `[]`; `[7]` |
| F78.2 | three orders, `a` and `c` both at 5 and `b` at 3, sorted by `o => o.Total`; `x => x % 2` of `[5,3,2,6,1,4]` | their ids are `["b", "a", "c"]`; `[2, 6, 4, 5, 3, 1]` |
| F78.3 | the call returned as `list<Order>`; as `list<int>`; a named function as the key; a named function over another type; the call inside a lambda handed to `List.Map`; inside an author's own `ByKey<T, K>`; thirty stages of a pipe | compiles; refused: *"returns a value its signature does not declare"*; `[3, 2, 1]`; refused once: *"calls Enum.SortBy with arguments that disagree about T"*; `[[1, 2], [-1, 3]]`; `[3, 2, 1]`; `[1, 2, 3]` |
| F78.4 | `xs \|> Enum.SortBy(x => x * x)` | as the direct call |
| F78.5 | an argument typed `list<int> \| map<string, int>` | refused once: *"may be a list or a map"* |
| F78.6 | an argument typed `map<string, int>`; `int`; `term`; `list<Order> \| Order`; a call to a function nobody declared | each refused as argument 1 the row does not accept, with nothing said of two kinds; the last refused once, as the undeclared call |
| F78.7 | a program calling the row | its import chunk holds `lists:keysort/2` and no capitalised module; no `Enum.beam` is written |
| F78.8 | `module Enum`; `module Shop.Collections.Enum` with its own `SortBy` | refused: *"`Enum` is a reserved qualifier"*; compiles and runs |
| F78.9 | `Enum.SortBy(xs, 1)` under `using Shop.Collections`; `Shop.Collections.Enum.SortBy(xs, 1)` in full | refused: *"`Enum` means two things here"*, printing `Shop.Collections.Enum.SortBy(`; runs the user's function |
| F78.10 | `Enum.Frobnicate(xs)`; `Enum.SortBy(xs)` | *"`Enum` has no operation of that name"*, with no import advice; *"`Enum.SortBy` takes 2 arguments"* |
| F78.11 | `List.SortBy(xs, x => x)` | *"`List` has no operation of that name"* |
