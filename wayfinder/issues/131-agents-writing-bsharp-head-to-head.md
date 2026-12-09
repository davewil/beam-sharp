# 131 — Do agents write B# faster to a correct answer than Elixir or Gleam?

Type: research
Status: resolved 2026-12-09 — [ENG-1147](https://linear.app/davewil/issue/ENG-1147)
Blocked by: —

## Why this is raised

David stated the goal on 2026-12-06: **agentic development, readable by a human when required,
familiar to the largest audience possible, with BEAM/OTP behind it.** The project has evidence for
the last part and none for the first:

- **BEAM backing is measured.** On the AoC 2026 real inputs on an Apple M4, B# runs at 1.0–1.3×
  Elixir wherever the two programs do the same work
  ([comparisons README](../../aoc/2026/comparisons/README.md), "Benchmarks on Apple Silicon").
- **Agentic development is not.** The audition (`handoff/audition-switch/`) measures agents
  *implementing the compiler* from the spec. Nothing measures agents *writing programs* in B#, and
  that is what the goal is about.

The bet is that two properties make B# easier for an agent than the BEAM's existing languages: brace
syntax the models have seen far more of (C#, Java, TypeScript), and a checker that refuses a
non-exhaustive clause set at compile time, naming the unhandled shape, where Elixir finds it at
runtime. Both are plausible and neither is measured. This ticket measures them.

## The experiment

Same agent, same tasks, written blind in three languages, scored the same way.

- **Languages:** B#, Elixir, Gleam. Gleam is the statically typed BEAM language already in use;
  Elixir is the incumbent. Elixir runs with its current type checker on.
- **Tasks:** AoC 2026 Days 1–6, because twelve reference answers already agree across five
  languages in `aoc/2026/comparisons/`. More tasks follow if the first run is informative.
- **What the agent gets:** the task, the language's own documentation (for B#, `LANGUAGE.md` and
  `STANDARD-ENVIRONMENT.md` only), the compiler or runtime, and the example input. It does not get
  any existing solution in any language.
- **Scored, per task and language:**
  1. compiles (or loads) on the first attempt, yes or no;
  2. compiler or runtime runs until both answers are correct;
  3. faults the compiler caught before any run, against faults found only by running;
  4. lines in the final solution;
  5. a blind human read of the final solution: could a reviewer say what it does in one pass.
- **Run** each task several times per language, with the model and settings recorded, because one
  run per cell is noise.

**The training-data gap is a variable, not noise** (David, 2026-12-06). Models have seen a great
deal of Elixir, some Gleam and no B#, so a cold B# run measures the language and the missing
corpus together. B# therefore runs in two arms:

- **B# cold:** the documentation above and nothing else.
- **B# primed:** the same, plus context that stands in for the corpus the models never saw:
  `compiler/examples/` and a sheet mapping the C# idiom an agent reaches for to the B# form that
  replaces it (a loop to clause heads or a comprehension, `switch` to clause heads, a `foreach`
  accumulator to `List.Fold`).

Cold against primed measures how much of B#'s cost is unfamiliarity, and how much of it context
can buy back. Primed against Elixir measures the language itself. If priming closes most of the
gap, the primer is worth shipping as tooling beside `bsc`, because it is the B# corpus an agent
loads instead of having been trained on one.

**What decides it:** if B# needs fewer runs to a correct answer than both others, and item 3 shows
the checker doing the catching, the bet holds and the language work continues as it is. If not,
item 3 says where to look first: B#'s diagnostics, or the friction the AoC solutions already met
(a `when` cannot call a function; there is no repeat-until form).

## Constraints

- **This repository is public.** Advent of Code puzzle text and real inputs may not be committed,
  and the agent needs the puzzle text to solve the task. Task briefs and inputs stay outside the
  repo, as the real inputs already do; the repo holds the harness, the scores and the agents'
  solutions only.
- **Blind means blind.** A session that has seen this repository's AoC solutions cannot be the agent
  under test.

## First run: AoC 2026 Days 1–6, 2026-12-06

The harness, the idiom sheet, all 72 scored runs and each agent's final solution are in
[`prototypes/131-agents-head-to-head/`](../prototypes/131-agents-head-to-head/README.md). That
README says how a run is set up and what each score means.

**Setup.**

- **Model.** Every agent under test is `claude-sonnet-5-5` at default settings, run headless
  (`claude -p`).
- **Isolation.** Each agent worked in a scratch directory outside the repo with safe mode and
  restricted mode on. It had no CLAUDE.md, memory, hooks or MCP. The agent's file tools and shell
  were confined to the directory, and a pilot confirmed that reads outside it are refused.
  **The programs the agents wrote were not isolated.**
  - `./check` and `./run` compiled and ran each program as the harness's user, with the network.
    The program inherited the agent's environment: the harness's, minus Claude Code's
    `CLAUDE_CODE_*` variables, with `PATH` set to the toolchains. Grading ran it with the
    harness's whole environment, but the agent only ever learned right or wrong from that.
  - The programs could read and write every file that user can reach (the real inputs, the
    answers held in the harness, other runs' directories), and start any program.
  - `./check` and `./run` themselves sat in the agent's directory, where an agent can rewrite
    them.

  The only check was a scan of each solution for file paths afterwards. The evidence says nothing
  used that access (`bench.py first-run-evidence` reproduces it, on the machine that ran it):
  - no line of the 357 solution snapshots names a path, reads the environment, opens a socket or
    starts a process;
  - all 162 commands were unchanged when the runs ended;
  - no agent's file tools wrote to one.

  The harness now runs agents' programs in a sandbox and keeps the commands out of the agents'
  reach. The [harness README](../prototypes/131-agents-head-to-head/README.md) describes both.
- **What it could read.** The puzzle with its answers stripped, the example files, its arm's
  docs, and two commands, `./check` and `./run`.
- **Grading.** The harness ran the final program on the real input, which the agent never saw. It
  would have resumed the session with "part N wrong" up to twice; no run needed it.
- **Toolchains.** Erlang/OTP 28.5, Elixir 1.20.1 with its type checker on, Gleam 1.18.1 with
  `simplifile` for file reading, and `bsc` from master.
- **Caps.** 40 compile-or-run calls and 30 minutes per run. No run hit either cap.

**Table.** There were 18 runs per arm: six days, three runs each. A *version* is one distinct
source text the agent compiled or ran. An agent that runs `./check; ./run 1; ./run 2` on the same
file makes one attempt, not three. Calls made before any solution file existed are left out in
every language: they test nothing. They happened when the agent's shell write of the file was
refused (17 in Gleam, 8 in B# primed, 7 in Elixir).

| | Elixir | Gleam | B# cold | B# primed |
|---|---|---|---|---|
| Both answers right, first submission | 18 / 18 | 18 / 18 | 18 / 18 | 18 / 18 |
| 1. Compiled at the first attempt | 18 / 18 | 9 / 18 | 6 / 18 | 8 / 18 |
| 2. Versions to a correct answer, mean (median) | 1.0 (1) | 1.5 (1.5) | 2.2 (2) | 2.1 (2) |
| 2. Compile-or-run calls to a correct answer, mean | 1.0 | 2.1 | 3.2 | 3.2 |
| 3a. Faults the compiler caught (versions refused) | 0 | 9 | 19 | 17 |
| 3b. Faults found only by running (versions that crashed) | 0 | 0 | 1 | 1 |
| 4. Lines in the final solution, median non-blank | 36.5 | 66.5 | 44 | 52 |
| 5. Cold reader: one pass enough (yes / partly / no) | 14 / 4 / 0 | 18 / 0 / 0 | 12 / 6 / 0 | 16 / 2 / 0 |
| 5. Reader's account judged correct | 18 | 18 | 17 | 18 |
| Model cost per run | $0.04 | $0.07 | $0.34 | $0.23 |
| Wall time per run, median | 18 s | 25 s | 46 s | 49 s |

Versions to a correct answer, by day, as the mean of three runs:

| Day | 1 | 2 | 3 | 4 | 5 | 6 |
|---|---|---|---|---|---|---|
| Elixir | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 |
| Gleam | 2.0 | 1.7 | 1.3 | 1.0 | 1.7 | 1.3 |
| B# cold | 2.0 | 1.3 | 2.3 | 1.3 | 2.0 | 4.0 |
| B# primed | 1.0 | 1.3 | 3.0 | 1.3 | 2.0 | 3.7 |

![Six panels comparing the four arms: attempts, first-time compiles, compiler-caught and run-found faults, cost and time](../prototypes/131-agents-head-to-head/results/agents-head-to-head.svg)

**What it shows.**

- **Every arm solved every day, so these tasks do not separate the languages on correctness.**
  All 72 runs gave both right answers on the first submission. No version anywhere ran to
  completion with a wrong answer that was an attempt at the puzzle. The one wrong-answer version
  on record is a B# primed agent running `String.Split("abc", "")` to learn how it behaves. With
  this model, Days 1–6 sit below the difficulty where a language costs a wrong answer. The arms
  differ only in how many attempts, how much money and how much time an answer took.
- **B# took more attempts than both other languages, so the bet does not hold on this run.**
  Elixir wrote a program that compiled and was right at the first attempt in all 18 runs. Gleam
  averaged 1.5 versions, B# cold 2.2 and B# primed 2.1. Elixir compiled first time 18 of 18 times,
  Gleam 9, B# cold 6 and B# primed 8.
- **B#'s checker does nearly all the catching (item 3), but what it catches is mostly the agent
  not knowing B#, not bugs.** B# refused 19 versions at compile time (cold) and 17 (primed). Each
  arm had one crash, and both crashes were real faults: `Int.FromString("")` on an empty field,
  and a parser that raised on a Day 6 line. Gleam's 9 refusals were type mismatches and unknown
  names. Elixir had no refusals, no crashes, and no type-checker warnings. The refusals the B#
  agents hit, counted once per distinct message:

  | | cold | primed |
  |---|---|---|
  | Exhaustiveness: a missing case, or a `_` the compiler would have named | 12 | 2 |
  | A guard that calls a function | 0 | 11 |
  | Syntax | 8 | 4 |
  | Other type or form refusals | 5 | 7 |

  The table counts each distinct refusal (line and message) once per run. Each message is listed in
  [`results/bsharp-refusals.json`](../prototypes/131-agents-head-to-head/results/bsharp-refusals.json).

  The exhaustiveness refusals named cases the input never contains, such as `Product([])` for a
  list that always has three items, or `Split([])`. One refused a pair of complementary guards,
  `Max(a, b) when a >= b` and `Max(a, b) when a < b`, as non-exhaustive, because the checker does
  not read guards. Each was fixed by adding a `raise` clause or rewriting the head. None of the
  refusals sampled was a fault that would have changed an answer.
- **Priming changed which errors the agents made, not how many.** The primed arm made fewer
  exhaustiveness mistakes (2 against 12) but called functions in guards 11 times; the cold arm
  never did. Eight of those 11 calls were to built-ins: `Map.Get`, `Map.Has`, `Set.Has`, `Set.Size`
  and `List.Length`. The other three were to the agent's own functions. The idiom sheet says a guard "uses operators and comparisons only", then
  adds that it "cannot call a function you wrote". The second clause names only your own
  functions, so a reader can take built-ins to be allowed. **The wording may have invited the
  error.** The sheet is left as it was run. Priming did lower cost ($0.23 against $0.34 per run),
  and readability rose (16 one-pass reads against 12). It barely moved attempts:
  - 2.1 versions against 2.2, and 3.2 raw calls in both arms;
  - 8 first-time compiles against 6.
- **The missing corpus shows up as cost and time.** A B# run cost about 6 times (primed) to 9
  times (cold) as much as an Elixir run and took about two and a half times as long. All 36 B# agents opened the 4,100-line
  `LANGUAGE.md`, and the pilot transcript shows the cold agent reading all of it before writing a
  line.
- **Readability shows no clear difference between B# and Elixir at three runs per cell.** The cold
  reader judged one pass enough for 18 of 18 Gleam solutions, 16 primed B#, 14 Elixir and 12 cold
  B#. The gaps between B# and Elixir are two runs either way. The only reader account not judged
  fully correct was a cold B# one, judged partial. B# solutions were longer than
  Elixir's (median 44 and 52 lines against 36.5) and shorter than Gleam's (66.5).

**Limits of this run.**

- One model, `claude-sonnet-5-5`, chosen by the harness author for cost; Opus might separate the
  arms differently. Three runs per cell.
- Tasks easy enough that every arm reached the right answer.
- A reader from the same model family as the writers.
- The documentation was not comparable across arms:
  - B# got its 4,100-line reference, written for implementers rather than programmers, and
    `STANDARD-ENVIRONMENT.md`. The primed arm also got the examples and the idiom sheet.
  - Gleam got its standard library's source, not a language guide.
  - Elixir got `./doc` for its built-in documentation, which no Elixir agent used.

  Elixir and Gleam rely on what the model already knows, and that is the corpus gap the ticket
  names.
- The agents could use read-only and edit shell commands inside their directory (`cat`, `grep`,
  `sed`) besides `./check` and `./run`. No agent ran a compiler, runtime or interpreter any other
  way: every attempt to was refused.

A harder task set, where answers can come out wrong, is what would test the half of the bet that
says the checker catches faults Elixir finds only at runtime. Here there were almost no such faults
to catch.

## Second run: the same design, 2026-12-08

Same tasks, arms, model, caps and scoring, three runs per cell, in
[`results-2026-12-08/`](../prototypes/131-agents-head-to-head/results-2026-12-08/manifest.json)
beside the first. Its manifest records the commit, `bsc` and Claude Code versions and the docs'
hashes. No run was capped, void or an infrastructure error, and no log shows a sandbox refusal.

**What differed from the first run.**

- **The sandbox.** The agents' programs ran sandboxed, the commands sat outside the agent's
  directory and were named by full path, and the agent's environment was an allowlist.
- **`bsc` and its docs.** `bsc` came from current master, which adds two features since the first
  run: five standard operations allowed in a guard
  ([ticket 132](132-a-standard-operation-in-a-guard.md)), and test declarations. `LANGUAGE.md`
  gained 75 lines describing them, and `STANDARD-ENVIRONMENT.md` gained notes on the five operations
  and on `assert … raises`. `IDIOMS.md` was not changed, so it still says a guard uses
  "operators and comparisons only".
- **Claude Code** was 2.1.339, against 2.1.333.

| | Elixir | Gleam | B# cold | B# primed |
|---|---|---|---|---|
| Both answers right, first submission | 18 / 18 | 18 / 18 | 18 / 18 | 18 / 18 |
| 1. Compiled at the first attempt | 18 (18) | 17 (9) | 17 (6) | 10 (8) |
| 2. Versions to a correct answer, mean | 1.0 (1.0) | 1.1 (1.5) | 1.1 (2.2) | 1.6 (2.1) |
| 3a. Versions the compiler refused | 0 (0) | 1 (9) | 2 (19) | 10 (17) |
| 3b. Versions that crashed | 0 (0) | 0 (0) | 0 (1) | 0 (1) |
| 4. Lines, median non-blank | 37 (36.5) | 72 (66.5) | 39 (44) | 49 (52) |
| 5. One pass enough / account correct | 18 / 18 | 18 / 17 | 18 / 18 | 18 / 18 |
| Model cost per run | $0.05 ($0.04) | $0.06 ($0.07) | $0.32 ($0.34) | $0.17 ($0.23) |
| Wall time per run, median | 25 s (18 s) | 32 s (25 s) | 36 s (46 s) | 41 s (49 s) |

The first run's figure is in brackets.

**Where it differs, and why.**

- **B# cold went from the most attempts to level with Gleam.** It averaged 1.1 versions against
  2.2, and compiled at the first attempt 17 times against 6. Its distinct refusals fell from 25
  (12 of them exhaustiveness) to 2: a function declared twice and a call with the wrong arity.
- **The compiler explains almost none of it.** Every B# version the first run refused was
  compiled again with today's `bsc`
  ([`first-run-refusals-recompiled.json`](../prototypes/131-agents-head-to-head/results-2026-12-08/first-run-refusals-recompiled.json)).
  34 of the 36 are still refused, and the 2 now accepted are
  primed versions with a `Set.Size` guard, which ticket 132 allowed. The cold arm's 19 refusals
  are all still refusals. So the cold agents wrote different programs: their solutions use 22
  `switch` expressions against 68, and 48 comprehensions against 20.
- **Gleam moved the same way without any change to its compiler.** Gleam compiled first time 17
  times against 9, and its calls before any solution file existed fell from 17 to 0. Elixir was
  already at the floor.
- **What made the agents change is not isolated.** The new Claude Code version, the sandboxed
  commands named by full path, and run-to-run variation at three runs per cell all differ
  together. Nothing in this run separates them.
- **B# primed now trails B# cold.** It took 1.6 versions to cold's 1.1 and compiled first time 10
  times to cold's 17. Five of its 12 distinct refusals are still calls in a guard: three to
  `Map.Get`, which ticket 132 left refused, and two to the agent's own functions.

![Six panels comparing the four arms in the second run](../prototypes/131-agents-head-to-head/results-2026-12-08/agents-head-to-head.svg)

## Decisions entry

<!-- This ticket's entry. Read whole, here; the map (ENG-165) carries one line. -->

```decisions-entry
- [Agents writing B# head to head](issues/131-agents-writing-bsharp-head-to-head.md)
  — **Agents reach a correct B# program every time, and B#'s refusals are their real mistakes;
  the bet that B# takes fewer attempts than Elixir does not hold.** Two runs of 72, AoC 2026 Days
  1–6, `claude-sonnet-5-5`, three runs per cell. Every run in every arm, B# cold and primed
  included, gave both right answers at the first submission. Elixir led both runs, at one
  version to a correct answer in all 36 runs. B#'s gap to Gleam was between none and modest:
  cold B# took 2.2 versions to Gleam's 1.5 in the first run and 1.1 to 1.1 in the second. Why
  the attempt counts moved between the runs is **unresolved**: Claude Code (2.1.333 against
  2.1.339) and the commands' location and full paths changed together, three runs per cell
  leaves room for chance, and today's `bsc` still refuses 34 of the first run's 36 refused
  versions. The refusals named real mistakes by the agent, chiefly a missing case, a call in a
  guard, a spelling from another language, and a guard pair the checker does not credit, and
  none would have changed an answer. Not decided here; the work this evidence points at:
  whether B# accepts another language's spelling or names its own
  ([136](issues/136-another-languages-spelling.md)); whether complementary guards are credited
  for exhaustiveness ([137](issues/137-guards-that-cover-every-case.md)); whether `At`, `Max`,
  `Min` and `Find` live under `Enum` ([138](issues/138-where-max-min-find-and-at-live.md));
  `List.First` and `List.Last` with their `?` forms; and a B# sheet for agents. The guard-call
  refusal already names its fix and needs none
  ([ENG-1147](https://linear.app/davewil/issue/ENG-1147)).
```
