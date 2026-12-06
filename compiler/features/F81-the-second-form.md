# F81 — the second form: `Map.?Get` and `Int.?FromString` answer where the plain call crashes

**Status**      **built 2026-12-05**, not closed — 37 tests in `second_form_tests`, the last five added on 2026-12-06 and red
                before their fix. The first
                25 were written on 2026-12-02 against the trunk of that day and parked
                unlanded; replayed onto `1dd8496`, 23 were red and two controls green. Of the
                six for `Int.?FromString`, five were red before its row and one is a control.
                `check-reserved-qualifiers.sh` gained P9 to P12 and one output more for `Int`,
                with eleven red cases for them in its self-test
**Implements**  [ticket 108](../../wayfinder/issues/108-the-second-forms-spelling.md) (the `?`
                after the qualifier's dot), [ticket 48](../../wayfinder/issues/48-a-map-type-in-the-prelude.md)
                Q8 and [ticket 96](../../wayfinder/issues/96-standard-environment-breadth.md) Q3
                (a pair, the plain name crashing), and
                [ticket 118](../../wayfinder/issues/118-the-list-and-map-rows-that-need-a-decision.md)
                Q5 for the key. Decides nothing
**Closes**      [ENG-324](https://linear.app/davewil/issue/ENG-324) **in part**: the marker
                and the first pair. [ENG-462](https://linear.app/davewil/issue/ENG-462) **in
                part**: the second form of `Int.FromString`
                ([ticket 97](../../wayfinder/issues/97-conversions.md) Q2)
**Depends on**  F75 (a row's signature as B# source), F62 (the row table and `otp_args/3`),
                F45 (the polymorphic signature), F33 (`map<K, V>`), F77 (the plain form of
                `Int.FromString`)
**Leaves**      the other pairs ENG-324 names: `Map.Find`, `Map.Update/3`, `List.First`,
                `Last` and `At`. See *Left*

## Why this one now

A dictionary could be built, grown and walked (F75) and not read. Reading one value out by its
key went through `using :maps { get }` or `{ find }`, whose declared return is `term`, so every
read was followed by a `ValidateAs` or a catch-all arm the checker could not see past. A tally,
the first program anyone writes over a dictionary, needed OTP for its one read.

## The program

```csharp
module Tally

type Counts = map<int, int>

public Counts Tallied(list<int> ids)
Tallied(ids) -> List.Fold(ids, Map.FromList([]), (counts, id) => Bump(counts, id))

private Counts Bump(Counts counts, int id)
Bump(counts, id) -> Map.Put(counts, id, SeenIn(counts, id) + 1)

private int SeenIn(Counts counts, int id)
SeenIn(counts, id) -> Map.?Get(counts, id) switch {
    :nothing => 0,
    n        => n
}

public int Count(list<int> ids, int id)
Count(ids, id) -> Map.Get(Tallied(ids), id)
```

It is `compiler/examples/Tally/tally.bs`, which also has `Top3`, the product of the three
largest counts.

`Map.?Get(counts, id)` compiles to `maps:get(Id, Counts, nothing)` and its type is
`option<int>`, so the two arms close the switch with no catch-all. `Map.Get(m, id)` compiles to
`maps:get(Id, M)` and is an `int`; on a key the map does not hold it crashes with OTP's own
`{badkey, Id}`, which `bsc` prints as `crashed: badkey 5`.

## The rule

- **`?` after a qualifier's dot is the call's own token.** `Map.?Get(m, k)` parses by two new
  productions beside the two that parse `Map.Get(m, k)`. The lexer already emitted a lone `?`
  (for the optional-field refusal, ticket 26 §4), so nothing was added to it, and `yecc` reports
  6 shift/reduce and 0 reduce/reduce conflicts before and after.
- **The marker rides in the operation's name, and only inside the compiler.** The parser hands
  on the same `e_qcall` node with the name `'?Get'` (`bs_lower:marked/1`), and `bs_lower:form/1`
  reads it back as `{second, 'Get'}`. Every pass that walks a qualified call is unchanged, the
  pipe and the valve included, and `{'Map', '?Get', 2}` is an ordinary key in the row table. No
  B# name can begin with `?`, so the encoding cannot collide with a function an author wrote.
- **A pair is two rows over one OTP function.** Both forms are `maps:get`: the plain one
  `maps:get/2`, the marked one `maps:get/3` with `:nothing` as the constant third argument
  (F75's `{atom, A}` order entry). The signatures are B# source, as every declared row's is:

  | Row | Target | Signature |
  |---|---|---|
  | `Map.Get/2` | `maps:get/2`, swapped | `V Get<K, V>(map<K, V> m, term k)` |
  | `Map.?Get/2` | `maps:get/3`, swapped, with `:nothing` | `option<V> Get<K, V>(map<K, V> m, term k)` |

- **A row's signature may name the standard environment's own types.** `option<V>` did not
  resolve in a row's signature, which was read against an empty environment; it is now read
  against the one every module starts with, so a conversion's row can say `result<int, string>`.
- **The key is a sought value** (ticket 118 Q5). It is typed `term`, so it widens nothing, and
  `bs_check:sought_row/1` names it for both forms: a key whose type has no overlap with the
  map's key type is refused as `sought_never_found`, as `Map.Has` and `Map.Remove` refuse one.
- **The marker belongs to the standard environment alone** (ticket 108). On a user's module, by
  its short name or its full path, and on a protocol's name, the call is refused as
  `second_form_not_standard`, naming the call as written and the plain call to write instead.
  It is checked before the import is, so the advice is never *add a `using` line*. In the
  diagnostic's term `operation` is the plain name, here and in `no_second_form`: the tag
  already says the call was marked.
- **A pair that is decided and not built is told so.** `Map.?Update(m, k, f)` is the one such
  operation whose plain name already answers at another arity: ticket 118 Q4 made `Map.Update` with
  three arguments a pair and built the four-argument row that takes a default. It is refused
  under the same tag with `unbuilt` true, *"`Map.?Update` is not built yet"*, and is told what
  `Map.Update(...)` takes today. It says so at whatever arity the marked call was written,
  the fourth included: the message describes the pair that is decided and promises no other. The list is `bs_check:pairs_not_built/0`, and a pair leaves
  it when it is built.
- **A call nothing answers is the one complaint.** A lambda an argument would have handed its
  type to had nothing to be typed by, and that is not reported beside the refusal: the argument
  itself, or one in a `switch` arm, a tuple, a list or a brace there. A lambda in another call's arguments is reported as it is anywhere.
- **An operation with one form says so by its own name.** `List.?Sum(xs)` is refused as
  `no_second_form`, *"`List.Sum` has no second form"*, listing the pairs the qualifier does
  have. An operation the qualifier lacks under either form is the existing
  `unknown_reserved_operation`, printed without the marker: there is no `Frobnicate` to have a
  second form of.
- **A shadowed qualifier is refused as before** (ticket 67). Under a namespace import that
  also short-qualifies a user's module to `Map`, `Map.?Get(m, k)` *means two things*, as
  `Map.Get(m, k)` does. The path the diagnostic hands over is the user's function without the
  marker, since a user's module cannot carry one.

## A conversion's pair

```csharp
module Till

public int Quantity(string field)
Quantity(field) -> Int.?FromString(field) switch {
    (:error, text) => 0,
    n              => n
}
```

- **`Int.?FromString` is a `result<int, string>`** (ticket 97 Q2): a parse's failure has a
  reason worth carrying, the text it could not read, where a lookup's absence has none. In B# a
  `result<int, string>` is `int | (:error, string)`, so the call answers the number itself or
  `(:error, "1x")`, and two arms close a switch over it.
- **One row, `generated`**: `{'Int', '?FromString', 1}`, with the signature
  `result<int, string> FromString(string s)`. Its function is written into the calling module
  beside the plain form's, over the same `erlang:binary_to_integer/1`:

  ```erlang
  'bs@Int@?FromString@1'(S) ->
      try erlang:binary_to_integer(S)
      catch error:badarg -> {error, S}
      end.
  ```

- **The plain form is untouched.** It still raises `(:badarg, text)` (ticket 123), and is not
  written as the second form unwrapped: the two reasons differ, as ticket 123 says.
- **The gate reads the second form over `"1x"`**, which must print `(:error, "1x")`. Its
  self-test holds three red cases: the marker not parsing, the marked call crashing as the plain
  one does, and `:nothing`, the answer ticket 97 Q2 did not take.

## What the import chunk cannot see

erlc compiles `maps:get/2` to the `map_get` BIF and `maps:get/3` to instructions, so the
compiled module imports neither. The lowering is read from the emitted forms instead (the
`.abstr` file `bsc -o` writes): two remote calls to `maps:get`, one of two arguments and one of
three ending in the atom `nothing`. The import chunk still shows that no `Map` module is called.

## Findings

- **The sought-key rule refused the gate's own first probes.** P9 and P10 first read a literal
  missing key, `Map.?Get(Map.FromList([(1, n)]), 2)`. The map's key type is the singleton `1`,
  so the call was refused before it ran: *"looks for 2 in a collection whose keys are 1"*. The
  probes now take the key as an argument. A test of a missing key has to hide the key from the
  checker.
- **The crash is OTP's, and nothing decided its wording.** `Map.Get` on a missing key raises
  `error:{badkey, K}`. Ticket 48 Q8 says the plain form is assertive and names `raise` as a
  mechanism; this build writes no `raise` and keeps OTP's crash, which already names the key.
  If the crash should be B#'s own, that is a change to the row's target, and a decision.
- **`option<V>` at `V = term` is [ticket 64](../../wayfinder/issues/64-failure-types-collapse-at-term.md)'s
  question, open.** `Map.?Get` over a `map<string, term>` is typed by the clause that types a
  user's `option<T> F<T>`, so it answers as that does today and moves with it when 64 resolves.
  F81.14 pins the two together and asserts neither answer.

## Left

- **The other pairs.** `Map.Find`, `Map.Update/3`, `List.First`, `Last` and `At` are ENG-324's
  and are not rows. `First` and `Last` have no OTP function that answers `:nothing`, so their
  marked forms are generated, as `List.Insert` is. Two questions were looked for in
  `wayfinder/issues/` on 2026-12-02 and not found answered:
  - **What `Map.Find` is beside `Map.?Get`.** Ticket 96's roster, which it says is not a
    round of questions, lists `Find → option<V>` over `maps:find`. That is what `Map.?Get`
    returns, so the row may now be the same operation under a second name.
  - **Where `List.At` counts from.** No ticket says. Ticket 118 took Elixir's rules for
    `List.Insert`'s index, which counts from zero, and `lists:nth/2` counts from one.
- **The other conversions.** `Float.?FromString` and `String.?FromBinary` are pairs under
  ticket 97 and have no rows, plain or marked.

## Scenarios

| Id | Given | Then |
|---|---|---|
| F81.1 | `Map.Get` of `{1 => n}` at `1`; at `2`; of `{ "a" = n }` at `"b"` | `n`; `crashed: badkey 2`, exit 1; `crashed: badkey "b"` |
| F81.2 | `Map.?Get` of `{1 => n}` at `1`; at `2` | `n`; `:nothing`, exit 0 |
| F81.3 | `Map.Get` over `map<string, int>` returned as `int`; as `string`; `Map.?Get` returned as `option<int>`; as `int`; `Map.Get({ "a" = n, "b" = 2 }, "a")` | compiles; refused; compiles; refused, naming `:nothing`; `n` |
| F81.4 | `Map.?Get(...) switch { :nothing => 0, v => v }` with no catch-all | compiles, and answers `n` and `0` |
| F81.5 | `Map.Get(m, 5)` and `Map.?Get(m, :k)` over `map<string, int>`; a `term` key; `5` over `map<string \| int, int>` | both refused, naming the call as written; both compile |
| F81.6 | `m \|> Map.?Get(k)`; `m \|> Map.Get(k)` | as the direct calls |
| F81.7 | `Orders.?All(n)` and `Shop.Orders.?All(n)` on a user's module; `Orders.All(n)` | refused as a second form, naming `Orders.All(`, with no import advice and no syntax error; runs |
| F81.8 | `List.?Sum(xs)`; `Map.?Frobnicate(m)`; `Map.?Get(m)` | *"`List.Sum` has no second form"*; *"Map.Frobnicate/1 … no operation of that name"*; *"`Map.?Get` takes 2 arguments"* |
| F81.9 | `Enumerable.?Reduce(t, 0, f)` on a protocol's name | refused as a second form |
| F81.10 | `Go(m, k) when Map.?Get(m, k) == 1` | refused as a call in a guard, spelled `Map.?Get` |
| F81.11 | one program calling both forms | the emitted module calls `maps:get(K, M)` and `maps:get(K, M, nothing)`; its import chunk names no capitalised module |
| F81.12 | `type Card = { Title: string, Notes?: string }` | refused as before: *"no optional fields"* |
| F81.13 | `Map.?Get(m, k)` and `Map.Get(m, k)` under `using Shop` with a `Shop.Map` | both *"`Map` means two things here"*; the marked one prints `Shop.Map.Get(...)` and never `Shop.Map.?Get` |
| F81.14 | `Map.?Get` over `map<string, term>` returned as `term`; a user's `option<T> F<T>` called at `T = term` | the two compile or are refused together |
| F81.15 | `examples/Tally`: `Seen([4,7,4,9,4], 4)`; `Seen(..., 5)`; `Top3([4,7,4,9,4,7,9,9,9,1])`; `Count([4,7,4], 5)` | `3`; `0`; `24`; `crashed: badkey 5` |
| F81.16 | `Int.?FromString(s)` of `"42"`; `"-7"`; `"1x"`; `""`; `Int.FromString("1x")` beside it | `42`; `-7`; `(:error, "1x")`; `(:error, "")`; `crashed: badarg "1x"` |
| F81.17 | `Int.?FromString(s) switch { (:error, text) => 0, n => n }`; the call returned as `option<int>`; the `:error` arm returning `text` | compiles with no catch-all and answers `0` for `"1x"`; refused: *"returns a value its signature does not declare"*; `"1x"` |
| F81.18 | a program calling the second form | its import chunk holds `erlang:binary_to_integer/1` and no capitalised module |
| F81.19 | `Int.?FromString(n)` of an `int` | refused, naming `Int.?FromString` |
| F81.20 | `List.?Sum(xs)` | the refusal ends *"Write `List.Sum(...)`, which takes 1 argument."* |
| F81.21 | `Map.?Update(m, "a", n => n + 1)` | one error: *"`Map.?Update` is not built yet"* and *"`Map.Update(...)` takes 4 arguments"*; not *"has no second form"*, and the lambda is not blamed |
| F81.23 | `Map.?Update(m, "a")`, the marked call at another arity | *"`Map.?Update` is not built yet"* too, as is the call with four arguments: the pair is named by its operation, not by the arity written |
| F81.24 | `List.Frobnicate(xs, b switch { true => x => x + 1, false => x => x })`; the same with `[x => x + 1]`, `[x => x, ..[y => y]]`, `(x => x + 1, 2)` and `{ F = x => x + 1 }`; `List.?Sum(Wrap(xs, x => x + 1))` where `Wrap` takes an `int` there | one error each for the first five; the last reports the lambda too, since it is `Wrap`'s argument |
| F81.22 | `List.Frobnicate(xs, x => x + 1)` | one error, *"no operation of that name"*; the lambda is not blamed |
