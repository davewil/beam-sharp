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
| `results-2026-12-08/` | The second run, laid out as `results/`, plus `manifest.json`: the commit, `bsc` and Claude Code versions and the docs' hashes it ran from. `first-run-refusals-recompiled.json` holds each distinct B# version the first run refused, compiled again with both runs' `bsc`. |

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

   Every arm also gets `TASK.md`, `puzzle.md` and the example files. Its commands, `check` and
   `run` (and `doc` for Elixir), are in `/tmp/b131/cmd/<id>/`, outside the scratch directory, and
   `TASK.md` names them by that path. Each command clears its environment before it starts the
   harness. This README calls them `./check` and `./run` for short.
3. The agent is `claude -p` with its working directory set to the scratch directory. The flags are:
   - `--model claude-sonnet-5-5`
   - `--safe-mode --restricted --strict-mcp-config --disable-slash-commands`, so there is no
     CLAUDE.md, memory, hook, plugin or MCP server, and the file tools are confined to the scratch
     directory
   - `--tools Read,Write,Edit,Glob,Grep,Bash` and `--permission-mode acceptEdits`
   - Bash allowed for the run's own `run`, `check` and `doc`, by their full paths. Claude Code
     also lets read-only and edit commands through inside the directory (`cat`, `ls`, `grep`,
     `sed`, a heredoc write). Any other command needs approval, which headless mode refuses. It
     refuses `printenv`, `env` and `echo "$VAR"` too. Across all 72 transcripts, no agent ran a
     compiler, runtime or interpreter except through `./check` and `./run`; 15 `python3` attempts
     were all refused.
   - An environment holding only `HOME`, `USER`, `LOGNAME`, `PATH` and the locale, which is all
     `claude -p` needs to sign in.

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
7. Everything an agent wrote runs in a `sandbox-exec` sandbox: compiling it (Elixir runs a
   module's top-level code when it compiles), running it on an example, grading it, and `./doc`.
   In the sandbox the program gets:
   - an environment built from nothing: `PATH` to the toolchains, the locale, `HOME` set to its
     own directory, and a scratch `TMPDIR`;
   - no network and no name lookups (the resolver's services are denied too, as a second layer);
   - no hard links or symlinks, no Apple events, no LaunchServices, and no signals to any
     process outside its own sandbox;
   - no programs but the toolchains, `/bin/sh` and the `/bin/bash` it starts, `/usr/bin/env`, and
     the `basename` and `dirname` their launcher scripts call: not `osascript`, `open` or
     `launchctl`, and not a program it wrote;
   - writes only to its own directory and the scratch directory;
   - reads only from its own directory, the scratch directory, `bsc`, the toolchains, and the
     listing of `/` itself (Gleam needs it). So it cannot read the real inputs, the answers in
     `bench.py`, another run's solution, or anything else on the machine. Grading copies the real
     input in beside the solution. File metadata stays readable, because path lookup needs it.

   Each program runs in its own process group, killed when it ends. A program can still detach a
   process into a new session (`erl -detached`), so after each one the harness also kills every
   process whose working directory is in the program's directories, except those descended from
   the harness's own line: the agent's `claude -p` and shell sit in the workdir too, and they are
   that line. A detached process that changes directory survives the sweep. It is still
   sandboxed, and it can write only to its own directory.

   Before any agent code runs, the harness checks once that `sandbox-exec` applies a profile; if
   it is missing or refuses, the harness stops rather than running the program without it. Every
   snapshot is also still scanned for anything that could reach a file it was not handed:
   absolute paths, `..`, `b131`, `secret`, `input.txt`, or a directory listing.
   `suspect_solution_lines` records the hits. A run with any hit is marked `void`, is not counted
   as solved, and is left out of the table. A symlink is never taken for a solution file.

   `bench.py selftest` shows each of these fail closed. It calls the commands as an agent does and
   runs a program that tries to open a socket, read a canary environment variable, open its
   command and `bench.py` for writing, read a real input, list the home directory, start
   `osascript`, start a script it wrote, look up a host name, signal the harness, make a
   symlink, and detach an `erl`. It also runs the program through the grading path with the
   canary in the harness's own environment, and checks the agent's own environment for the
   canary. Without the sandbox, in the first run's form, every probe succeeds; with it, every one
   is refused. The command is called from a shell in the workdir, standing in for the agent,
   which must outlive it. The evidence scan below is shown firing on each form it looks for and
   silent on a plain solution. It looks for the usual spellings, including calls made through
   `apply`; it errs towards false hits, which are read by hand.
   `selftest --agent` adds two short `claude -p` calls. They show that an agent's Write tool and
   shell cannot change its commands once they are outside its directory, and that the agent
   can still call its `check` by full path and finish its session. `bench.py regrade`
   grades the first run's 72 solutions again in the sandbox and checks that each gives the answer
   it gave when it ran.

### The first run's isolation

The first run (2026-12-06) predates the sandbox. Its agents were confined as above, but the
programs they wrote were not:
- they ran as the harness user, with the network, read and write access to every file that user
  can reach, and any program to start. Through `./run` they had the agent's environment, which
  was the harness's minus `CLAUDE_CODE_*`, with `PATH` set to the toolchains; grading gave them
  the harness's whole environment;
- the commands were in the agent's own directory, where `selftest --agent` shows an agent can
  rewrite them;
- the agent's `claude -p` had the harness's environment minus `CLAUDE_CODE_*`.

The path scan was the only check. Nothing used that access, as `bench.py first-run-evidence`
shows on the machine that ran it:
- no solution snapshot matched the scan;
- no line of any solution snapshot names a path, reads the environment, opens a socket or starts
  a process;
- all 162 commands were byte-identical to what the harness wrote when the runs ended, and no
  agent's file tools wrote to one.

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
B131_ROOT=/tmp/b131b python3 harness/bench.py setup --aoc /path/to/checkout/aoc/2026 --repo . \
    --bsc compiler/_build/default/bin/bsc --results results-2026-12-08   # a new root and directory per run
python3 /tmp/b131b/h/bench.py run-all --jobs 4      # resumable: a run with a result file is skipped
python3 /tmp/b131b/h/bench.py read-all --jobs 4
python3 harness/bench.py selftest          # each check fails without its fix: the type-warning count, the sandbox, symlinks
python3 harness/bench.py selftest --agent  # also an agent cannot change its commands (two short claude -p calls)
python3 harness/bench.py regrade           # the first run's solutions grade as they did, in the sandbox
python3 harness/bench.py first-run-evidence  # the first run's programs and agents stayed in their directories
python3 /tmp/b131b/h/bench.py refusals
python3 /tmp/b131b/h/bench.py table
python3 harness/chart.py results-2026-12-08
```

The toolchains are pinned in `bench.py`: Erlang/OTP 28.5, Elixir 1.20.1, and Gleam 1.18.1 from
mise's install directories. The first run (2026-12-06) used:

- `bsc` built from master at the commit the run started from (sha256
  `517eb595aecccd8baf5721c92231da4f3686ac436957e2cc9d2f2b5b57411325`)
- Claude Code 2.1.333, with `claude-sonnet-5-5` for the agents, the reader and the judge
