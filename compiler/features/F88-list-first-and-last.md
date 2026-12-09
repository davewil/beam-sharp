# F88 — `List.First` and `List.Last`, each a pair

**Status**      **built 2026-12-09**, not closed — 15 tests in `list_first_last_tests`, all 15 red
                before the rows went in. `check-reserved-qualifiers.sh` gained P13 to P15, with six
                red cases for them in its self-test
**Implements**  [ticket 96](../../wayfinder/issues/96-standard-environment-breadth.md) Q3 (every
                operation that can find nothing is a pair, the plain name crashing),
                [ticket 108](../../wayfinder/issues/108-the-second-forms-spelling.md) (the `?` after
                the qualifier's dot), and [ticket 138](../../wayfinder/issues/138-where-max-min-find-and-at-live.md)'s
                premise that `First` and `Last` live under `List`, as Elixir's do. Decides nothing
**Closes**      [ENG-324](https://linear.app/davewil/issue/ENG-324) **in part**: two more pairs
**Depends on**  F81 (the marker, `option<T>` in a row's signature), F75 (a row's signature as B#
                source), F62 (the row table and `otp_args/3`)
**Leaves**      `At`, `Max`, `Min` and `Find`, whose qualifier is ticket 138's open question;
                `Map.Find` and `Map.Update/3`. See *Left*

## Why this one now

A list's first element was read with a clause head, `Newest([o, .._]) -> o`, and an empty list
needed a second clause that every caller wrote for themselves. `List.First` and `List.Last` were
decided as pairs on 2026-09-25 and were the two ticket 138 found settled under every rule.

## The program

```csharp
module Desk

type Order = (int, string)

public string LatestCustomer(list<Order> orders)
LatestCustomer(orders) -> Customer(List.First(orders))

public int OldestId(list<Order> orders)
OldestId(orders) -> Id(List.Last(orders))

public string Banner(list<Order> orders)
Banner(orders) -> List.?First(orders) switch {
    :nothing      => "no orders yet",
    (_, customer) => customer
}

public int FirstOrderId(list<Order> orders)
FirstOrderId(orders) -> List.?Last(orders) switch {
    :nothing => 0,
    (id, _)  => id
}

private string Customer(Order o)
Customer((_, c)) -> c

private int Id(Order o)
Id((id, _)) -> id
```

The list is newest order first. `LatestCustomer` of `[(3, "cy"), (2, "bo"), (1, "ann")]` is
`"cy"`, `OldestId` is `1`, `Banner([])` is `"no orders yet"` and `FirstOrderId([])` is `0`. `LatestCustomer([])` crashes:
the plain name is the assertive one.

## The rule

Four rows in `bs_check:declared_rows/0`:

| Row | Target | Signature |
|---|---|---|
| `List.First/1` | `erlang:hd/1` | `T First<T>(list<T> xs)` |
| `List.?First/1` | generated | `option<T> First<T>(list<T> xs)` |
| `List.Last/1` | `lists:last/1` | `T Last<T>(list<T> xs)` |
| `List.?Last/1` | generated | `option<T> Last<T>(list<T> xs)` |

- **The plain forms are OTP's functions, called at the site.** On `[]`, `hd/1` raises `badarg` and
  `lists:last/1` has no clause, so `bsc` prints `crashed: error:badarg` and
  `crashed: error:function_clause`. These are OTP's own crashes, kept as F81 kept `{badkey, K}`.
- **No OTP function answers `:nothing`, so the marked forms are generated** into the calling
  module, as `Int.?FromString` is:

  ```erlang
  'bs@List@?First@1'([X | _]) -> X;
  'bs@List@?First@1'([]) -> nothing.

  'bs@List@?Last@1'([]) -> nothing;
  'bs@List@?Last@1'(Xs) -> lists:last(Xs).
  ```

- **The element's type flows through.** Over a `list<string>` the plain form is a `string` and
  the marked form an `option<string>`, so two arms, `:nothing` and a value, close a `switch` over
  it with no catch-all. An argument that is no list is refused, naming the call as written.
- **`List` now has pairs**, so `List.?Sum(xs)` is told the second forms `List` has:
  `List.?First` and `List.?Last`.

## The gate

`check-reserved-qualifiers.sh` P13 reads `(List.?First(xs), List.?Last(xs), List.?First(ys),
List.?Last(ys))` over `[3, 5, 7]` and `[]` and requires `(3, 7, :nothing, :nothing)`; the first
and last elements differ, so a `?Last` lowered as `?First` answers `3` and is red. P14 and P15
run `List.First` and `List.Last` over `[]` and require a crash. The self-test's six red cases are
trunk before F88 (both forms refused as unknown operations), `?Last` lowered as `?First`, the
marker lowered to the plain form, and each plain form answering `:nothing`.

## Findings

- **The two plain forms crash differently.** `List.First([])` is `badarg` and `List.Last([])` is
  `function_clause`, and neither names anything, as there is nothing to name. Ticket 96 Q3's
  example says an empty list crashes "via `raise`"; no ticket decided what the crash is, as F81
  found for `Map.Get`. Making the two alike, or B#'s own, is a change to each row's target and a
  decision.
- **`option<T>` at a `T` holding `:nothing`.** `List.?First` over a `list<option<int>>` answers
  `:nothing` for an empty list and for a list whose first element is `:nothing`, as `Map.?Get`
  does over a `map<K, option<V>>`. That is [ticket 64](../../wayfinder/issues/64-failure-types-collapse-at-term.md)'s
  question for every second form, and it is not asked here.

## Left

- **`At`, `Max`, `Min`, `MaxBy`, `MinBy` and `Find`.** Ticket 138 asks whether they live under
  `Enum`, as Elixir's do. `List.At` is still refused as an operation `List` does not have.
- **`Map.Find` and `Map.Update/3`**, as F81 left them.
- **A plain form in a guard.** `hd/1` is a guard BIF; `List.First` is not among F85's guard rows,
  and no ticket asked for it.

## Scenarios

| Id | Given | Then |
|---|---|---|
| F88.1 | the `Desk` program over `[(3, "cy"), (2, "bo"), (1, "ann")]` and `[]` | `LatestCustomer` `"cy"`; `OldestId` `1`; `Banner` `"cy"` and `"no orders yet"`; `FirstOrderId` `1` and `0` |
| F88.2 | `List.First` and `List.Last` of `[3, 5, 7]` | `3`; `7` |
| F88.3 | `List.First([])`; `List.Last([])`, the list an argument | `crashed: error:badarg`, exit 1; `crashed: error:function_clause`, exit 1 |
| F88.4 | `List.?First` and `List.?Last` of `[3, 5, 7]`; of `[]` | `3` and `7`; `:nothing` and `:nothing`, exit 0 |
| F88.5 | either plain form over `list<string>` returned as `string`; as `int`; `String.Split(List.First(lines), ",")`; either marked form returned as `option<int>`; as `int` | compiles; refused; `["a", "b"]`; compiles; refused, naming `:nothing` |
| F88.6 | `List.?Last(xs) switch { :nothing => 0, v => v }` with no catch-all | compiles, and answers `7` and `0` |
| F88.7 | `List.?First(n)` of an `int`; `List.Last(s)` of a `string` | refused, naming `List.?First`; refused, naming `List.Last` |
| F88.8 | `xs \|> List.First()`; `xs \|> List.?Last()` | as the direct calls |
| F88.9 | one program calling all four | its `.abstr` calls `erlang:hd/1` and `lists:last/1`; its import chunk names no capitalised module |
| F88.10 | `List.?Sum(xs)` | *"`List.Sum` has no second form"*, naming `List.?First` and `List.?Last` |
| F88.11 | `List.?First(xs, 1)` | *"`List.?First` takes 1 argument"* |
