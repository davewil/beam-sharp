# Agents writing AoC 2026 Days 1–6: Elixir, Gleam and B#

This is the harness, scores and solutions for ticket 131
(`wayfinder/issues/131-agents-writing-bsharp-head-to-head.md`). The results and what they show are
written up in the ticket.

## What is here

| Path | What |
|---|---|
| `IDIOMS.md` | The C#-to-B# idiom sheet given to the primed B# arm. It is part of what is being tested. |
| `harness/bench.py` | The whole harness: setup, the agents' tools, the driver, grading, the cold reader and the table. |
| `harness/truth.json` | A one-paragraph description of each day, written for the readability judge. It is not puzzle text. |
| `results/runs/<id>.json` | One scored run: arm, day, repetition, model, settings, every check and run call, and the readability read. |
| `results/solutions/<id>/` | The agent's final solution for that run. |
| `results/summary.json` | The per-arm aggregate that `bench.py table` writes. |
| `results/bsharp-refusals.json` | Every distinct B# compile refusal the agents saw, with its class, written by `bench.py refusals`. |
| `results/agents-head-to-head.svg` | The chart in the ticket, drawn from `summary.json` by `harness/chart.py`. |

Puzzle text, example inputs and real inputs are not in the repository. `setup` copies them from
the gitignored `aoc/2026/DayNN/` of a checkout that holds them.

## How a run works

1. `setup` builds `/tmp/b131/`. The neutral path is deliberate: nothing an agent can see names this
   project. Into it go a copy of this script and `bsc`; puzzle briefs with the "Your puzzle answer
   was" lines removed (setup asserts that no answer string survives); the real inputs, under
   `secret/`; the B# docs; and a Gleam project with `gleam_stdlib` 1.3.0 and `simplifile` 2.7.0
   already fetched and compiled.
2. `run-one` makes a fresh scratch directory, `/tmp/b131/work/<id>/`, holding only what that arm may
   read:

   | Arm | Gets |
   |---|---|
   | Elixir | `./doc NAME`, which prints Elixir's built-in documentation |
   | Gleam | the stdlib and simplifile source under `build/packages/` |
   | B# cold | `LANGUAGE.md`, `STANDARD-ENVIRONMENT.md` |
   | B# primed | the B# cold docs, plus `IDIOMS.md` and `compiler/examples/` |

   Every arm also gets `TASK.md`, `puzzle.md`, the example files and the two commands `./check` and
   `./run`.
3. The agent is `claude -p` with its working directory set to the scratch directory. The flags are:
   - `--model claude-sonnet-5-5`
   - `--safe-mode --restricted --strict-mcp-config --disable-slash-commands`, so there is no
     CLAUDE.md, memory, hook, plugin or MCP server, and the file tools are confined to the scratch
     directory
   - `--tools Read,Write,Edit,Glob,Grep,Bash` and `--permission-mode acceptEdits`
   - Bash allowed for `./run`, `./check` and `./doc`. Claude Code also lets read-only and edit
     commands through inside the directory (`cat`, `ls`, `grep`, `sed`, a heredoc write). Any
     other command needs approval, which headless mode refuses. Across all 72 transcripts, no
     agent ran a compiler, runtime or interpreter except through `./check` and `./run`; 15
     `python3` attempts were all refused.

   A pilot confirmed that a Read or `ls` outside the directory is refused. Each transcript is also
   audited for paths outside the directory (`outside_paths`).
4. `./check` and `./run` are the only way to compile or run. Each call is logged with a snapshot of
   the solution and its phase: `compile_error`, `runtime_error`, `timeout` or `ok`.
5. When the agent stops, the harness runs the final solution on the real input, which the agent
   never sees. If an answer is wrong, the session is resumed with only "Part N: wrong answer" (or
   "crashed", "did not finish", "does not compile"), at most twice.
6. Caps, counted across the whole run:
   - 40 `./check` + `./run` calls
   - 30 minutes of wall time
   - 60 s per `./run`
   - 120 s per part on the real input

   A capped run counts as a failure. A run that ends on an API or harness error is recorded as
   `infra_error`; `run-all` reruns it, and `table` leaves it out. It is never scored as a failure.
7. An agent's program runs outside the agent's sandbox, because `./run` executes it as the
   harness user. Every snapshot is therefore scanned for anything that could reach a file it was
   not handed: absolute paths, `..`, `b131`, `secret`, `input.txt`, or a directory listing.
   `suspect_solution_lines` records the hits. A run with any hit is marked `void`, is not counted
   as solved, and is left out of the table. In this run, no solution had a hit.

## The scores (ticket 131's five items)

The unit is a **version**: a run of consecutive calls on identical source. An agent that writes
`./check; ./run 1 x; ./run 2 x` makes one attempt, not three. A call made while no solution file
exists is left out in every language (`no_source_calls`): Gleam builds an empty project and fails
at run time, while Elixir and B# fail at compile time, so counting it would misfile it by language.

1. **Compiled first time** (`compiled_first`): the first version did not stop at a compile error.
2. **Attempts to correct** (`attempts_to_correct`): every snapshot is graded afterwards on the real
   input. This is the 1-based count of versions up to and including the first that gives both
   right answers. `calls_to_correct` and `calls` count raw calls.
3. **Faults the compiler caught** (`versions_compile_error`, plus `versions_type_warning` for
   Elixir), set against **faults found by running** (`versions_runtime_error` for crashes and
   timeouts, and `versions_wrong_answer` for versions that ran but were wrong on the real input).
   A wrong-answer version can be a probe rather than an attempt, so read the solution before
   counting one as a fault.
   - Elixir's type checker reports warnings, not errors, and the program still runs. A call whose
     output carried one is counted as a type-checker catch.
4. **Lines** (`lines_nonblank`) in the final solution.
5. **One-pass read**. A cold reader (`claude -p`, no tools, same model) is given only the solution
   file. It describes what the program computes and gives `VERDICT: yes|partly|no` for whether one
   pass was enough. A second call compares that description with `truth.json` and gives
   `ACCURACY: correct|partial|wrong`. The reader sees the file name, so it knows the language from
   the extension.

## Running it

```bash
export LC_ALL=en_US.UTF-8
python3 harness/bench.py setup --aoc /path/to/checkout/aoc/2026 --repo . --bsc compiler/_build/default/bin/bsc
python3 /tmp/b131/h/bench.py run-all --jobs 4      # resumable: a run with a result file is skipped
python3 /tmp/b131/h/bench.py read-all --jobs 4
python3 /tmp/b131/h/bench.py selftest      # the Elixir type-warning count fires, and stays silent on the fix
python3 /tmp/b131/h/bench.py refusals
python3 /tmp/b131/h/bench.py table
python3 harness/chart.py
```

The toolchains are pinned in `bench.py`: Erlang/OTP 28.5, Elixir 1.20.1, and Gleam 1.18.1 from
mise's install directories. The first run (2026-12-06) used:

- `bsc` built from master at the commit the run started from (sha256
  `517eb595aecccd8baf5721c92231da4f3686ac436957e2cc9d2f2b5b57411325`)
- Claude Code 2.1.333, with `claude-sonnet-5-5` for the agents, the reader and the judge
