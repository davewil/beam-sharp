# F86 — a test is a declaration, and `assert` is its one assertion

**Status**      **built 2026-12-07**, not closed — tests in `test_declaration_tests` (34: the first 15 red before
                the implementation, as the parse refused `test`; F86.13–15 seen red with each fix disabled;
                F86.16–20 red until the reviews' findings were fixed; one, a user's own `Old_test`, a control); `check-test-declarations.sh` P1–P8 and
                six self-test defects, written after the build, which the repo's order does not allow
**Implements**  [ticket 133](../../wayfinder/issues/133-a-test-is-a-declaration.md): `test "name" -> body`
                is a declaration the compiler knows; `assert` is legal only in a test body, in
                three forms, each lowering to the term EUnit's own macro raises. Decides nothing
**Closes**      [ENG-1159](https://linear.app/davewil/issue/ENG-1159),
                [ENG-1130](https://linear.app/davewil/issue/ENG-1130)
**Depends on**  ticket 121's measurement that EUnit runs any exported `*_test/0`; F8 (`var` binds,
                a bare `=` matches); the foreign wrapper's emitted `try` (ticket 15 §4)
**Leaves**      an `assert var` bind that may fail; `bsc test`; the declared-`apply` route outside
                tests; a test ending in `raises name` before an unmarked signature
                ([ENG-1162](https://linear.app/davewil/issue/ENG-1162)). Each waits for a program that needs it

## Why this one now

AoC 2026 Day 7's solver raises in three places, and its tests did not say so: the one route to it, a
foreign `:erlang.apply` with a `foreign_error` channel, was found only while asking. The first round
of ticket 133 offered a function to catch the raise. David sent it back to survey ExUnit, pytest,
Rust, Swift Testing, Go, xUnit and EUnit, and the answer was a test the compiler knows, with one
assertion that sees its own expression. EUnit already defines the failure terms and prints them,
so the compiler raises those and every BEAM runner reports them.

## The program

```csharp
module Day07

test "a line that repeats what is known" ->
    assert Find(["A is at 1,1", "B is +0,+0 from A", "B is at 1,1"], "B") == [1, 1]

test "two lines that disagree" ->
    assert Find(["A is at 1,1", "A is at 2,2"], "A") raises (:contradiction, _, _)
```

## What the compiler gained

- **Three keywords.** `test`, `assert` and `raises` in `bs_lexer.xrl`, and in all three regex
  editor grammars, which `check-tokens.sh` requires.
- **The grammar.** `decl -> test_decl`: `'test' string_lit '->' test_steps`, a step being a `var`
  binding or `'assert' assertion`, and `assertion -> expr_low ['raises' pattern]`. A step is never
  a bare expression, so `assert` at a step's start cannot be read as one. `assert` is also an
  expression, at `raise`'s precedence, so that one written elsewhere is refused by the checker in
  its own words rather than by the parser. The AST is `{e_assert, L, Form, Text}`, `Form` being
  `{eq, A, B, OpLoc}`, `{bool, E}` or `{raises, E, Pat, RaisesLoc}`. Measured with `yecc`: 6
  shift/reduce conflicts before, 9 after. The 3 new ones are a `raises` pattern ending in a name
  or a record pattern followed by a lowercase name, read as the pattern's binder, as every
  existing conflict on those patterns is; it arises only before a signature with no visibility
  keyword. The tree-sitter grammar takes the same reading, through `prec.right` on
  `record_pattern`.
- **The source text.** A parse keeps only where each node starts, so `bs_lower:assert_texts/3`,
  run in `bsc:parse_string/2` where the source and its tokens are in hand, cuts each assertion's
  expression and pattern text from the source. A step ends at the first later token on a later
  line no further right than its `assert`. The lexer skips `//` comments, so the cut text drops
  any it crosses, outside a string or a quoted atom.
- **The checker.** After `declared/4` and `--api` have read the decls, `desugar_tests/1` turns each
  test into a public `:ok '<name>_test'()` whose body binds each assertion to `_`, so every later
  pass meets an ordinary function. It refuses a second test of one name (`duplicate_test`,
  compiling only the first) and an `assert` in any other function (`assert_outside_test`).
  `type_of` types an assertion's operands and is `:ok`; the bare form must be a `bool`
  (`assert_not_bool`). A `raises` pattern is typed by `pattern_type`, as an arm's is, and a type
  prefix or relational pattern nested in it is refused as `raises_pattern_nested`, whose advice is
  a value or a `== n` pin, since an arm's advice has nowhere to go in a test. A refused `assert`
  outside a test has its text slot marked `refused` and types as `none`, so it is reported once. A
  `raises` pattern also goes through the walk that refuses a `switch` arm's rebinding
  (`rebinds/3`), and the emitter counts its `== name` reads as used, as an arm's are. A test named for a function of no arguments the module declares is
  refused too (`test_name_taken`), since the two would merge into one function. `expr_vars` reads its operands, so an unbound name in one is reported.
  A test in `index.bs` is refused in its own words (`test_in_index`). A diagnostic raised in a
  test's body is wrapped `{in_test, Name, Payload}`, as a block's arm is `in_block`, in
  `check_file`, where the function's arity is known, since a user's function of the same name at
  another arity is not the test;
  `bs_diag` keeps `function` the emitted name and adds `test`, and the text prints
  `the test "name"`, substituted after formatting since most messages print the function
  with `~s`, which refuses a character past Latin-1.
- **The emitter.** `assertEqual`, `assert` and `assertException` terms, built as EUnit's macros
  build them: `[{module, M}, {line, L}, {expression, Text}, …]`. `raises` is a `try` whose `of`
  clause raises `unexpected_success` (an `of` clause's raise is not caught by its own `catch`), and
  whose `catch` matches `error:` the pattern, lowered as a switch arm's is, or raises
  `unexpected_exception` with the class, reason and stack. The `try` is the body of a fun applied
  at once, so the names its pattern binds stay the assert's own: a bare `try` exports them as
  unsafe, and a second assert binding the same name would not compile.
- **The source text.** `bs_lower:assert_texts/3` cuts each assertion's text from the source; the
  `(` an equality's left side leaves unclosed are counted as tokens, since a template is one
  token and a paren inside it is not one. A token's column is not its position in the line: leex
  counts a character by its UTF-8 width and a tab to its next stop, and a file arrives as bytes, so
  the cut reads the column back by leex's rule.
- **What moved.** AoC 2026 Days 1 to 7 and `test-tooling.sh`'s made-up days are written with
  `test` and `assert`, and `aoc/2026/Check` is deleted. Day 7 gained tests for its three raises.

## Scenarios

| Id | Scenario |
|---|---|
| F86.1 | a test compiles to an exported `'<name>_test'/0` that EUnit finds and passes |
| F86.2 | a failing `assert a == b` raises `assertEqual` with the module, line, B# source text, the right side as `expected` and the left as `value` |
| F86.3 | a failing `assert e` over a `bool` raises `assert` with `expected` `true` and `value` `false` |
| F86.4 | `assert e raises p` passes when `e` raises a reason that matches `p` |
| F86.5 | `assert e raises p` fails with `unexpected_success` and the value when `e` returns |
| F86.6 | `assert e raises p` fails with `unexpected_exception` when `e` raises a reason `p` does not match |
| F86.7 | `assert` outside a test body is refused, naming the test declaration |
| F86.8 | `assert e` over a value that is not a `bool` is refused |
| F86.9 | two tests with one name in a module are refused |
| F86.10 | `assert Total(:nope) == 1` in a test is refused at the call's line and column with the same argument error a function body gets, and the module does not compile |
| F86.11 | a test is not part of the module's API: `bsc --api` does not list it |
| F86.12 | a test body of several lines runs each line, and a `var` it binds reaches the next |
| F86.13 | a test named for a function of no arguments the module already declares is refused, naming the function |
| F86.14 | a `//` comment after an assertion is not part of its expression or pattern text; a `//` inside a string is |
| F86.15 | a diagnostic in a test's body names `the test "name"` in its text, any characters included, while its `function` stays the emitted name; a test in `index.bs` is refused as a test |
| F86.16 | a `raises` pattern is an arm's pattern: `== n` compares with `n`, and a bare name already in scope is refused as rebinding it |
| F86.17 | two tests of one name in two files of a module are refused; `assert (a == b)` reports `a` as its expression; an `assert` in a clause guard is refused as outside a test |
| F86.18 | a paren inside a template is not counted when `assert (a == b)` is trimmed, and text past ASCII before `==` or `raises` is cut where it stands; a type or comparison nested in a `raises` pattern is refused in words that fit a test, not crashed on; two `raises` patterns in one test may bind one name; an `assert` outside a test is refused once, not also as the `:ok` its function was not declared to return |
| F86.19 | a diagnostic in a user's function named like a test's, `Adds_test(int x)` beside `test "Adds"`, names that function, not the test |
| F86.20 | `assert Boom(1) raises (a, == a)` fails when the raise is `(1, 2)`: the pin reads the `a` the first position bound |
