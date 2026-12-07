# 133 — Is a test a declaration the compiler knows?

Type: grilling
Status: resolved 2026-12-07 — [ENG-1159](https://linear.app/davewil/issue/ENG-1159)
Raised 2026-12-07 from AoC 2026 Day 7, whose solver raises in three places that no test reaches.
Blocked by: —

## Why this is raised

Day 7's solver raises for two lines that disagree, for a place that is not a whole number, and
for a place nothing pins down. The pushed README note and the Day 7 test file both say no test can
reach those raises, *"since a test cannot say it expects a raise"*.

**That is false.** Measured 2026-12-07 with `bsc` at af68d88: a test can catch a raise today, in
plain B#, through the wrapper [ticket 15](15-error-model.md) §4 has the compiler emit around a
foreign call declared with a `foreign_error` channel. Declare `:erlang.apply/2` that way and hand
it a lambda:

```csharp
module Check

using :erlang {
    result<list<term>, foreign_error> apply(term f, list<term> args)
}

// Passes when calling `f` raises `want`; fails with what happened instead.
public :ok Raises(fn() -> term f, term want)
Raises(f, want) -> Caught(:erlang.apply(f, []), want)

private :ok Caught(result<list<term>, foreign_error> r, term want)
Caught((:error, (:error, == want)), want) -> :ok
Caught(r, want) -> raise (:expected_raise, want, :got, r)
```

```csharp
// aoc/2026/Day07/day07_test.bs
public :ok Disagree_test()
Disagree_test() -> Check.Raises(() => Find(["A is at 1,1", "A is at 2,2"], "A"), (:contradiction, 1, 1))
```

Run through EUnit, the right reason passes, a wrong one fails with
`{expected_raise,{not_whole,1,2},got,{error,{error,{contradiction,1,1}}}}`, and a call that
returns fails with `{expected_raise,{contradiction,1,1},got,[1,1]}`.

Two things about that route are not chosen, they fell out:

- **The success type is a lie told to get past two refusals.** `result<list<int>, …>` is refused
  because no guard can check every element. `result<term, …>` is refused because `term` absorbs
  the failure channel. `list<term>` is the first type both refusals admit, and `Find` happens to
  return a list. A function returning an `int` would also pass, since nothing checks a foreign
  return's success member.
- **It works in any function, not only a test.** Ticket 15 §4 decided that there is no `try` in
  the surface, and that catching your own `raise` *"reverses a decision the author already made in
  the type"*. Declaring `:erlang.apply` with a `foreign_error` channel is a `try` around any lambda,
  in five lines.

Ticket 24 §7 writes a test's failure arm as `Assert` and `Fail`, which do not exist
([ENG-1130](https://linear.app/davewil/issue/ENG-1130)). That issue's questions (the qualifier,
what `Assert(false)` raises, a form that prints both wanted and got) follow this one and are not
asked here.

## What other languages do

The first round (2026-12-07) asked whether `Check.Raises` or a standard `Test.Raises` should catch
the raise. David sent it back: look at how ExUnit and its neighbours work first. Read across them,
expecting a raise is not a function question at all.

| | A test is | The assertion | Expecting a raise | Runner |
|---|---|---|---|---|
| ExUnit | `test "name" do … end` | `assert` sees the expression: `left == right` prints both sides, `assert {:ok, o} = f()` matches and binds | `assert_raise E, fn -> … end` | `mix test` |
| pytest | a `test_` function | a plain `assert`, rewritten at import to show its parts | `with pytest.raises(E):` | `pytest` |
| Rust | `#[test]` | `assert_eq!(a, b)` prints both | `#[should_panic(expected = "…")]` on the test | `cargo test` |
| Swift Testing (2024) | `@Test("name")` | `#expect(a == b)` sees the expression; it replaced XCTest's `XCTAssertEqual` family | `#expect(throws: E.self) { … }` | `swift test` |
| Go | `TestX(t *testing.T)` | none: `if got != want { t.Errorf(…) }` | not needed: an error is a returned value | `go test` |
| C# xUnit | `[Fact]` | a family of functions, `Assert.Equal(want, got)` and others, which never see the expression | `Assert.Throws<E>(() => …)` | `dotnet test` |
| EUnit | a `_test` function | macros: `?assertEqual`, `?assertMatch`, `?assert` | `?assertError(Pattern, Expr)` | none from the command line |

Three things hold across them:

- **The toolchains that own a compiler mark tests and run them**: `go test`, `cargo test`,
  `swift test`, `mix test`. The two that are libraries over a language they do not own (xUnit,
  EUnit) are where a runner has to be wired up, which is the README's second gap row.
- **The newer ones have one assertion that sees the expression**, not a family of functions.
  pytest rewrites, ExUnit and Rust use macros, and Swift moved from XCTest's family to `#expect`
  in 2024. A failing `assert got == want` reports both sides because the tool read the `==`. B#
  has no macros, but it does not need them: the compiler can read the `==` itself.
- **Every one that has exceptions scopes catching one to the test**: a context manager, an
  attribute on the test, or a test-only assertion. None of them offers it as a general `try`.
  That is ticket 15 §4's line, kept.

The BEAM already has the failure format. EUnit's macros raise
`{assertEqual, [{module, M}, {line, L}, {expression, Text}, {expected, W}, {value, V}]}` and its
siblings, and EUnit's runner prints each one as a report, measured on OTP 28 on 2026-12-07,
including a test whose function name has spaces in it.

## Q1

**Is a test a declaration the compiler knows, with `assert` as its one assertion?** Day 7's tests
would read:

```csharp
module Day07

test "the worked example" ->
    assert Shovel("example.txt") == [10185, 13797]

test "X found by working backwards" ->
    assert Find(Backwards(), "X") == [11, 15]

test "a line that repeats what is known" ->
    assert Find(["A is at 1,1", "B is +0,+0 from A", "B is at 1,1"], "B") == [1, 1]

test "two lines that disagree" ->
    assert Find(["A is at 1,1", "A is at 2,2"], "A") raises (:contradiction, _, _)

test "a place that is not a whole number" ->
    assert Find(["A is at 0,0", "B is at 1,1", "M is between A and B"], "M") raises (:not_whole, 1, 2)

test "a name nothing pins down" ->
    assert Find(["X is +1,+1 from Q"], "X") raises (:cannot_place, "X")
```

Each of the three raises is what Day 7's `Find` raises on those lines, run from `erl` on 2026-12-07.
If the first one returned instead, EUnit would print its own report with the B# source as the
expression. This is written by hand in the format measured above; the line number is
illustrative:

```
Day07: two lines that disagree_test...*failed*
**error:{assertException,[{module,'Day07'},
                  {line,14},
                  {expression,"Find([\"A is at 1,1\", \"A is at 2,2\"], \"A\")"},
                  {pattern,"(:contradiction, _, _)"},
                  {unexpected_success,[1,1]}]}
```

Under **no**, tests stay as today: public functions named `_test`, calling `Check.Equal`,
`Check.Each`, and `Check.Raises` over the declared `:erlang.apply` above.

### What the compiler gains under yes

- **The declaration.** `test "name" -> body` in the grammar, beside a function's clauses and
  `using`. It emits an exported `'name_test'/0`, which EUnit, `rebar3 eunit` and `mix test` find
  already. A body is ordinary B#, checked as any function body is.
- **`assert`, legal only in a test body**, in three forms, each lowering to the EUnit term above:
  - `assert a == b` → `assertEqual`, the right side as `expected`.
  - `assert e`, a `bool` → `assert`, with `expected` `true`.
  - `assert e raises p`, `p` a pattern → `assertException`: `unexpected_success` with the value,
    or `unexpected_exception` with what was raised instead. This is the only `try` the compiler
    emits outside a declared foreign boundary.
  The `expression` and `pattern` texts are the B# source spans the parser already records.
- **What it retires.** `aoc/2026/Check`, ENG-1130 (`Assert` and `Fail`: the one `assert` replaces
  both, and a failing `assert false` is the `Fail`), and the README's first gap row.
- **Not asked here, and following from yes:** a bind that may fail, `assert var [x, y] = e`, which
  would be the one place a destructuring bind may leave a residual, because the residual becomes the
  failure (ticket 24 §7 lamented losing exactly that report); `bsc test`, the runner that closes the
  second gap row; and whether the declared-`apply` route stays open outside tests.

## Decision

**Q1 answered 2026-12-07 (David): yes, build it.** A test is a declaration the compiler knows,
`test "name" -> body`, emitted as an exported `'name_test'/0` that any BEAM runner finds. `assert`
is legal only in a test body, in three forms (`assert a == b`, `assert e`, `assert e raises p`),
each lowering to the term EUnit's own macro raises, with the B# source as the expression. The
build is the compiler change listed under Q1, as feature F86. The three questions listed as
following from yes stay open until a program needs them.

## Decisions entry

<!-- This ticket's entry. Read whole, here; the map (ENG-165) carries one line. -->

```decisions-entry
- [A test is a declaration](issues/133-a-test-is-a-declaration.md) — **`test "name" -> body`
  is a declaration the compiler knows, and `assert` is its one assertion, legal only in a test
  body**: `assert a == b`, `assert e` and `assert e raises p`, each lowering to the term EUnit's
  own macro raises (`assertEqual`, `assert`, `assertException`), with the B# source as the
  expression, so every BEAM runner finds and prints it. Catching a raise stays confined to a test;
  ticket 15's no-`try` holds for program code. Taken from a survey of ExUnit, pytest, Rust, Swift
  Testing, Go, xUnit and EUnit: toolchains that own a compiler mark tests, the newer ones have one
  assertion that sees the expression, and none offers catching as a general `try`. Retires
  ENG-1130's `Assert`/`Fail`. Raised and decided 2026-12-07 by David from AoC 2026 Day 7
  ([ENG-1159](https://linear.app/davewil/issue/ENG-1159)). Open, following from it: an `assert var`
  bind that may fail, `bsc test`, and the declared-`apply` route outside tests.
```
