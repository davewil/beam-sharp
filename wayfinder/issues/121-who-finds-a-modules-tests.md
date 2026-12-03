# 121 — Who finds a module's tests?

Type: grilling
Status: withdrawn 2026-12-03, the day after it was raised — answered by
[ticket 24](24-testing-story.md) §7 and its "Out of scope", and by a measurement —
[ENG-1118](https://linear.app/davewil/issue/ENG-1118). Raised by Advent of Code 2026
([`aoc/2026/README.md`](../../aoc/2026/README.md))
Blocked by: —

## Why this was raised, and why it is withdrawn

Advent of Code 2026 needed its tests found and run on the first day, and did both in shell:
[`aoc/bin/day.sh`](../../aoc/bin/day.sh) listed a module's functions with `bsc --api` and ran each
one whose name started `Test`. This ticket was raised from that, and asked two questions in two
days. Each rested on a claim that was false.

**Q1, 2026-12-02: does a test fail by crashing?** It was asked on the claim that no ticket said
what a failing test is or what runs tests. [24](24-testing-story.md) says both:

- **§7**: the crash is the assertion. *"The idiom survives, but the failure arm must be written."*
- **Out of scope**: *"Test runner and framework. Already the map's tooling track. The
  language-level part is answered: 13 emits ordinary BEAM modules with specs, so any BEAM runner
  works and beam-sharp needs no runner of its own."*

Neither line is in 24's `## Decisions entry`, which says only *"Tests are ordinary beam-sharp, no
exemption"*. Both are in its body. If §7 is read as describing the BEAM's idiom and not as
deciding B#'s, Q1 is open and should be raised again on its own.

**Q2, 2026-12-03: does EUnit find a B# module's tests?** It was asked on the claim that B# cannot
spell a name EUnit looks for. Only `sum_test` had been tried, and that is refused because a
function's name starts with a capital. `Sum_test` was not tried. It compiles, and EUnit finds it.
So 24's line holds as written, and there is nothing to ask.

## What was measured

At `1cca8c3`, on OTP 29. Each transcript is condensed from an `erl -noshell -eval` run: the prompt
is added, and the stack frames are cut, the module's own among them.

```csharp
module Up

public :ok Sum_test()
Sum_test() -> Expect(List.Sum([1, 2, 3]), 7)

public :ok Length_test()
Length_test() -> Expect(List.Length([1, 2, 3]), 3)

private :ok Expect(int got, int want)
Expect(got, == got) -> :ok
Expect(got, want)   -> raise (:expected, want, :got, got)
```

Handed the module, EUnit finds both tests and reports the crash as the failure:

```
1> eunit:test('Up').
Up: Sum_test...*failed*
**error:{expected,7,got,6}
  Failed: 1.  Skipped: 0.  Passed: 1.
error
```

The same module with its tests named `TestSum` and `TestLength`:

```
1> eunit:test('Crash').
  There were no tests to run.
ok
2> eunit:test([{'Crash', 'TestSum'}, {'Crash', 'TestLength'}]).
Crash: TestSum...*failed*
**error:{expected,7,got,6}
  Failed: 1.  Skipped: 0.  Passed: 1.
error
```

`public :ok sum_test()` is refused: *syntax error before: sum_test*.

So a B# test that EUnit finds is a public function of no arguments whose name ends `_test`, which
is EUnit's rule and not B#'s. One named any other way runs when EUnit is handed its name.

## What is true beside this, and was not asked

- `Assert(...)` and `Fail(...)`, which 24 §7's example calls, do not exist: not in `LANGUAGE.md`,
  not in `STANDARD-ENVIRONMENT.md`, not in the compiler.
- A test's raised value is printed in Erlang's notation, `error:{expected,7,got,6}`, by `bsc` and
  by EUnit. A failed boundary guard's is printed in B#'s, `case_clause (:error, :enoent)`.
- `bsc` has no command that hands a module to a runner. The transcripts above are `erl` run by
  hand with `-pa` on `bsc`'s output directory.
- The AoC tests are not the shape EUnit finds. Each takes the path of the worked example and
  returns a verdict from [`aoc/2026/Check`](../../aoc/2026/Check/check.bs), where 24 §7 has a test
  crash. That is the AoC tooling's to change, and is why `day.sh` exists. **Changed 2026-12-03**
  ([ENG-1122](https://linear.app/davewil/issue/ENG-1122)): the tests are that shape now, and
  `day.sh` hands the day's module to EUnit.

## The withdrawn questions, as they were put

Kept word for word, because both were put to David. An answer to either now changes nothing.

### Q1 — 2026-12-02

Measured at `1cca8c3`. A test that returns a failing verdict is, to the compiler, a function that
returned a tuple:

```
$ bsc Verdict TestSum
(:fail, 6, 7)
$ echo $?
0
```

A test that crashes is already a failure:

```
$ bsc Crash TestSum
crashed: error:{expected,7,got,6}
$ echo $?
1
```

**Q1. Is this a failing test, with nothing more said about it?**

```csharp
module Crash

public :ok TestSum()
TestSum() -> Expect(List.Sum([1, 2, 3]), 7)

private :ok Expect(int got, int want)
Expect(got, == got) -> :ok
Expect(got, want)   -> raise (:expected, want, :got, got)
```

It compiles today, and it is the program behind the second transcript above.

- **Yes, a test fails by crashing**: this is 24 §7's idiom, in which the crash is the assertion.
  Whatever runs tests needs to know nothing about what one returns: it calls the function and
  reads whether it crashed, which `bsc` already reports with exit 1. Compiler delta in the
  language: none. One thing is owed in the tool: a raised value is printed in Erlang's notation,
  `error:{expected,7,got,6}`, where a failed guard's is printed in B#'s,
  `case_clause (:error, :enoent)`. A failing test's message should be B#. The AoC tests change from
  returning `Check.Verdict` to returning `:ok`, and `day.sh` stops comparing output with `:pass`.
- **No, a test returns a verdict**: the standard environment gains a verdict type that the runner
  reads, because nothing else tells `(:fail, 6, 7)` from any other tuple. Compiler delta: one
  compiler-known type, as `option<T>` and `result<T, E>` are, with a passing member and a failing
  one that carries what was got and what was wanted, and a runner that refuses a test returning
  anything else. `Check.Verdict` is that type written by hand, and it is `int` only.

Two things follow either answer, and are not asked here: which functions are tests, and what
command runs them all and fails when one does.

**Recommendation: yes.** It needs nothing new in the language, `bsc` already exits 1, and 24 §7
already calls the crash the assertion.

### Q2 — 2026-12-03

It was asked beneath this program and the two `Crash` transcripts above, with the sentences *"B#
cannot spell the other kind"* and *"So 24's line holds for running a test and does not hold for
finding one"*, both of which are false.

```csharp
module Crash

public :ok TestSum()
TestSum() -> Expect(List.Sum([1, 2, 3]), 7)

public :ok TestLength()
TestLength() -> Expect(List.Length([1, 2, 3]), 3)

private :ok Expect(int got, int want)
Expect(got, == got) -> :ok
Expect(got, want)   -> raise (:expected, want, :got, got)
```

**Q2. Does `eunit:test('Crash')` find these two tests?**

- **Yes**: 24's line stands as written, and the compiler makes it true. Compiler delta: beside each
  public function of no arguments whose name starts `Test`, `bs_emit` exports a second function
  under the name EUnit looks for, `'TestSum_test'/0`, which calls the first. Measured on a
  hand-written Erlang module with that pair: EUnit finds it and reports the crash. `rebar3 eunit`
  then runs B# tests with nothing more. The cost is in `LANGUAGE.md`, whose rule is that a function
  is exported under its name exactly as written: this is the first function with two names, and
  `bsc --api` has to say which it lists.
- **No**: 24's line is corrected to *a BEAM runner runs a B# test it is handed, and none finds
  one*. Finding them becomes `bsc`'s job, which already lists a module's public functions for
  `--api`. Compiler delta in the language: none. What the command is, and which functions it
  counts as tests, is the next question and is not asked here.

**Recommendation: no.** Every function has one name today, and `LANGUAGE.md` says the language
needs no mapping between PascalCase and snake_case anywhere. A second exported name is that
mapping, added for one runner's naming rule. `bsc` already has the list of functions, and
`day.sh` reads it today from shell.

## Decisions entry

*None. Nothing was decided here. What a failing test is and what runs one are said in 24's body,
§7 and "Out of scope", and not in its Decisions entry. This file records that each question was
asked on a false claim.*
