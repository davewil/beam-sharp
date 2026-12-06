# 131 — Do agents write B# faster to a correct answer than Elixir or Gleam?

Type: research
Status: claimed — [ENG-1147](https://linear.app/davewil/issue/ENG-1147)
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

## Decisions entry

Not yet resolved.
