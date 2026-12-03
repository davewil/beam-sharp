# 121 — Who finds a module's tests?

Type: grilling
Status: **open 2026-12-02** — [ENG-1118](https://linear.app/davewil/issue/ENG-1118), Backlog. Raised 2026-12-02 by
Advent of Code 2026 ([`aoc/2026/README.md`](../../aoc/2026/README.md)); Q1 withdrawn 2026-12-03, one question open (Q2)
Blocked by: —

## Correction, 2026-12-03

This ticket was raised as *Does a test fail by crashing?*, on the claim that no ticket said what a
failing test is or what runs tests. [24](24-testing-story.md) had said both:

- **§7**: the crash is the assertion. *"The idiom survives, but the failure arm must be written."*
- **Out of scope**: *"Test runner and framework. Already the map's tooling track. The
  language-level part is answered: 13 emits ordinary BEAM modules with specs, so any BEAM runner
  works and beam-sharp needs no runner of its own."*

Q1 asked for 24 §7 to be decided again, so it is withdrawn. Its text is kept below because it was
put to David on 2026-12-02. What is left is narrower: a measurement against 24's second line.

One caution on that reading. 24's `## Decisions entry` says only *"Tests are ordinary beam-sharp,
no exemption"*. That the crash is the assertion is in §7's body and not in the entry. If §7 is
read as describing the BEAM's idiom and not as deciding B#'s, Q1 is open after all and comes back.

## Why this is raised

24 decided that a test is ordinary B#, that its crash is the assertion, and that any BEAM runner
runs it. Advent of Code 2026 needed its tests found and run on the first day, and did both in
shell: [`aoc/bin/day.sh`](../../aoc/bin/day.sh) lists a module's functions with `bsc --api` and
runs each one whose name starts `Test`.

Two things are true beside the question and are not asked here:

- `Assert(...)` and `Fail(...)`, which 24 §7's example calls, do not exist: not in `LANGUAGE.md`,
  not in `STANDARD-ENVIRONMENT.md`, not in the compiler.
- The AoC tests return a verdict from [`aoc/2026/Check`](../../aoc/2026/Check/check.bs) and do not
  crash. That is the AoC tooling out of step with 24 §7. It waits on Q2, because under one answer
  `day.sh`'s test half goes away.

## Round 1 — 2026-12-02, corrected 2026-12-03

Measured at `1cca8c3`, on OTP 29.

### The program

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

It compiles today. `TestSum` fails and `TestLength` passes.

### What a BEAM runner does with it today

Both transcripts are condensed from `erl -noshell -eval` runs: the prompts are added, and EUnit's
own stack frames are cut.

Handed the module, EUnit finds nothing:

```
1> eunit:test('Crash').
  There were no tests to run.
ok
```

EUnit finds a test by its name: a function of no arguments whose name ends `_test`. The module
exports `'TestSum'/0` and `'TestLength'/0`, and B# cannot spell the other kind:
`public :ok sum_test()` is refused with *syntax error before: sum_test*.

Handed each function by name, EUnit runs both and reports the crash as the failure:

```
2> eunit:test([{'Crash', 'TestSum'}, {'Crash', 'TestLength'}]).
Crash: TestSum...*failed*
in function 'Crash':'Expect'/2 (crash.bs, line 11)
**error:{expected,7,got,6}
  Failed: 1.  Skipped: 0.  Passed: 1.
error
```

So 24's line holds for running a test and does not hold for finding one.

### The questions

**Q1. Is this a failing test, with nothing more said about it?** *Withdrawn 2026-12-03.* It showed
`TestSum` above and offered *yes, a test fails by crashing* against *no, a test returns a verdict*.
24 §7 is the yes.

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
