# 121 — Does a test fail by crashing?

Type: grilling
Status: **open 2026-12-02** — [ENG-1118](https://linear.app/davewil/issue/ENG-1118), Backlog. Raised 2026-12-02 by
Advent of Code 2026 ([`aoc/2026/README.md`](../../aoc/2026/README.md)); one question
Blocked by: —

## Why this is raised

[24](24-testing-story.md) decided that a test is ordinary B#, with no exemption, and that the
boundary it tests is the one `bsc --api` publishes. Its §7 example ends its arms in `Assert(...)`
and `Fail(...)`. Neither exists: not in `LANGUAGE.md`, not in `STANDARD-ENVIRONMENT.md`, not in the
compiler. No ticket says what a failing test is, how tests are found, or what runs them, and 24
left test file layout open by name.

Advent of Code 2026 needed all three on its first day and did them in shell.
[`aoc/bin/day.sh`](../../aoc/bin/day.sh) lists a module's functions with `bsc --api`, runs each
one whose name starts `Test`, and turns anything other than `:pass` into exit 1. The tests return a
verdict, from [`aoc/2026/Check`](../../aoc/2026/Check/check.bs):

```csharp
type Verdict = :pass | (:fail, int, int) | (:count, int, int)

public Check.Verdict TestPartOne(binary example)
TestPartOne(example) -> Check.Equal(PartOne(example), 186276)
```

What a failing test is comes first, because finding tests and running them both depend on it.

## Round 1 — 2026-12-02

Measured at `1cca8c3`.

### What `bsc` does with each kind of failure today

A test that returns a failing verdict is, to the compiler, a function that returned a tuple:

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

### The question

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
