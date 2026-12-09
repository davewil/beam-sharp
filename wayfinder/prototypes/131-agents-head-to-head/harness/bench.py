#!/usr/bin/env python3
"""Ticket 131 harness: agents writing AoC 2026 Days 1-6 in Elixir, Gleam and B#.

Everything the agents touch lives under ROOT (/tmp/b131), outside the repository, so that
no path an agent can see names the project. `setup` copies this file and `bsc` there; each
run's `run`, `check` and `doc` commands are thin wrappers in ROOT/cmd/<id>/, outside the
agent's directory, that call `ROOT/h/bench.py tool ...`, which logs every call with a snapshot
of the solution. Everything an agent wrote runs in a sandbox (see run_program).

Subcommands:
  setup                   copy toolchain, docs, puzzle briefs and secret inputs into ROOT
  tool WORKDIR CMD ...    (called by the agents' wrappers) check / run / doc
  run-one RUNID           drive one agent session to the end and score it
  run-all [--jobs N]      every pending run in the plan
  read RUNID              the cold readability read of one finished run
  read-all [--jobs N]
  table                   aggregate results into results/summary.json and print the table
  rescore                 recompute every score from the logs, keeping rounds and readings
  refusals                write results/bsharp-refusals.json from the transcripts
  selftest [--agent]      each check failing without its fix: type warnings, sandbox, symlinks
  regrade [--jobs N]      grade the committed solutions again in the sandbox, writing nothing
  first-run-evidence      what the first run's programs and agents did outside their directory

Puzzle text and real inputs never enter the repository: `setup` reads them from the
gitignored aoc/2026/DayNN/ of the main checkout given by --aoc.
"""

import argparse
import concurrent.futures as cf
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import time
import uuid

HARNESS_DIR = os.path.dirname(os.path.abspath(__file__))
# The copy `setup` makes lives in ROOT/h beside a `proto_dir` file naming the repo's prototype
# directory, so a copy always knows its own root. The repo's file uses B131_ROOT or /tmp/b131.
IN_COPY = os.path.isfile(os.path.join(HARNESS_DIR, "proto_dir"))
ROOT = os.path.dirname(HARNESS_DIR) if IN_COPY else os.environ.get("B131_ROOT", "/tmp/b131")
H = f"{ROOT}/h"
HOME = os.path.expanduser("~")
ERL_BIN = f"{HOME}/.local/share/mise/installs/erlang/28.5.0.3/bin"
EX_BIN = f"{HOME}/.local/share/mise/installs/elixir/1.20.1-otp-28/bin"
GLEAM_BIN = f"{HOME}/.local/share/mise/installs/gleam/1.18.1"
TOOL_PATH = f"{ERL_BIN}:{EX_BIN}:{GLEAM_BIN}:/usr/bin:/bin"

MODEL = "claude-sonnet-5-5"
ARMS = ["elixir", "gleam", "bs-cold", "bs-primed"]
DAYS = [1, 2, 3, 4, 5, 6]
REPS = 3
ATTEMPT_CAP = 40          # ./check + ./run calls per run, across all rounds
WALL_CAP_S = 30 * 60      # whole run, across all rounds
FEEDBACK_ROUNDS = 2       # times the agent is told a real-input answer is wrong
RUN_TIMEOUT_S = 60        # one ./run
GRADE_TIMEOUT_S = 120     # one part on the real input

ANSWERS = {
    1: ("689672100", "157068288"), 2: ("3895", "6337"), 3: ("300", "1219"),
    4: ("7928", "1844"), 5: ("14771", "43203833"), 6: ("943", "43,58"),
}

if IN_COPY:
    with open(f"{H}/proto_dir") as _f:
        PROTO_DIR = _f.read().strip()
else:
    PROTO_DIR = os.path.dirname(HARNESS_DIR)
# Each run writes into its own results directory, named once by `setup --results` and kept in
# ROOT/h, so a second run sits beside the first instead of over it. The repo's own file (regrade,
# first-run-evidence, selftest) always reads the first run's `results`.
_RD = f"{H}/results_dir"
if IN_COPY and os.path.isfile(_RD):
    with open(_RD) as _f:
        RESULTS = os.path.join(PROTO_DIR, _f.read().strip())
else:
    RESULTS = os.path.join(PROTO_DIR, "results")


def lang_of(arm):
    return "bs" if arm.startswith("bs") else arm


def setup_env():
    """For `setup` only, which is the harness's own work (fetching Gleam packages): never for a
    program an agent wrote."""
    e = dict(os.environ)
    e["PATH"] = TOOL_PATH
    e["LC_ALL"] = "en_US.UTF-8"
    e["LANG"] = "en_US.UTF-8"
    return e


# --------------------------------------------------------------------------- the sandbox
#
# Everything an agent wrote runs here: compiling it (Elixir runs module-level code at compile
# time, and a Gleam project's gleam.toml is the agent's), running it on the example, grading it on
# the real input, and `./doc`. The program gets a minimal environment built from nothing, no
# network, writes only to its own directory and a scratch directory, and no reads under ROOT or
# the home directory except its own directory, `bsc` and the toolchains. A program that could read
# ROOT could print the real input, the answers in this file, or another run's solution back to its
# agent. Metadata (stat) stays readable, because path lookup needs it.
#
# In SBPL the last matching rule wins, so each allow below narrows the deny before it.

SANDBOX_EXEC = "/usr/bin/sandbox-exec"
SANDBOX_PROFILE = """(version 1)
(allow default)
(deny network*)
(deny file-write*)
(allow file-write* (subpath (param "CWD")) (subpath (param "SCRATCH"))
       (literal "/dev/null") (regex #"^/dev/fd/[0-9]+$"))
(deny file-read-data)
(allow file-read-data (subpath (param "CWD")) (subpath (param "SCRATCH")) (literal (param "BSC"))
       (subpath (param "ERL")) (subpath (param "EX")) (subpath (param "GLEAM")) @SYSREAD@)
(deny file-link)
(deny file-write-create (vnode-type SYMLINK))
(deny signal)
(allow signal (target same-sandbox))
(deny process-exec)
(allow process-exec (literal (param "BSC")) (subpath (param "ERL")) (subpath (param "EX"))
       (subpath (param "GLEAM")) (literal "/bin/sh") (literal "/bin/bash")
       (literal "/usr/bin/env") @UTILS@)
(deny file-map-executable (subpath (param "CWD")) (subpath (param "SCRATCH")))
(deny lsopen)
(deny appleevent-send)
; The resolver's services: a second layer under deny network*, which on its own already
; refuses the selftest's lookup.
(deny mach-lookup (global-name-regex #"^com\\.apple\\.(coreservices\\.launchservicesd|lsd\\.)")
       (global-name "com.apple.mDNSResponder") (global-name "com.apple.dnssd.service"))
"""
# The system programs the toolchains' launcher scripts start, found by removing each candidate in
# turn and grading one solution per language: `elixir` calls basename, `gleam` dirname. Anything
# else (osascript, open, launchctl, a binary the program wrote) is refused.
EXEC_UTILS = ["/usr/bin/basename", "/usr/bin/dirname"]
# Reads outside the program's own directories, found the same way: Gleam lists `/` itself (not
# what is under it). The dynamic libraries load through file-map-executable, not file-read-data.
SYSTEM_READS = ['(literal "/")']


class HarnessError(RuntimeError):
    """The harness could not run the program as intended: never scored as the agent's fault."""


def program_env(cwd, scratch):
    """The whole environment of a program an agent wrote: nothing is inherited."""
    return {"PATH": TOOL_PATH, "LC_ALL": "en_US.UTF-8", "LANG": "en_US.UTF-8",
            "HOME": cwd, "TMPDIR": scratch}


_SANDBOX_OK = False


def sandbox_preflight():
    """Stop before any agent code runs if the sandbox cannot be applied. Checked once, on a
    program the harness chose, so an agent's program cannot fake the failure by what it prints."""
    global _SANDBOX_OK
    if _SANDBOX_OK:
        return
    if not os.access(SANDBOX_EXEC, os.X_OK):
        raise HarnessError(f"{SANDBOX_EXEC} is missing: refusing to run agent code")
    p = subprocess.run([SANDBOX_EXEC, "-p", "(version 1)(allow default)(deny network*)",
                        "/usr/bin/true"], capture_output=True, text=True)
    if p.returncode != 0:
        raise HarnessError(f"sandbox-exec does not apply a profile: {p.stderr.strip()}")
    _SANDBOX_OK = True


def run_program(argv, cwd, timeout, extra_env=None, confined=True):
    """Run a program an agent wrote, or a tool over its source, in the sandbox. `@SCRATCH@` in
    argv becomes a fresh scratch directory. `confined=False` exists only so that `selftest` can
    show each probe succeeding without the sandbox; no run is ever prepared that way."""
    token = uuid.uuid4().hex
    scratch = f"{ROOT}/tmp/{token}"
    os.makedirs(scratch)
    argv = [a.replace("@SCRATCH@", scratch) for a in argv]
    try:
        if confined:
            sandbox_preflight()
            e = program_env(cwd, scratch)
            e.update(extra_env or {})
            rp = os.path.realpath
            params = {"CWD": rp(cwd), "SCRATCH": rp(scratch), "ROOT": rp(ROOT), "HOME": rp(HOME),
                      "BSC": rp(f"{H}/bsc"), "ERL": rp(os.path.dirname(ERL_BIN)),
                      "EX": rp(os.path.dirname(EX_BIN)), "GLEAM": rp(GLEAM_BIN)}
            profile = (SANDBOX_PROFILE
                       .replace("@UTILS@", " ".join(f'(literal "{u}")' for u in EXEC_UTILS))
                       .replace("@SYSREAD@", " ".join(SYSTEM_READS)))
            cmd = [SANDBOX_EXEC, "-p", profile]
            for k, v in params.items():
                cmd += ["-D", f"{k}={v}"]
            try:
                return in_own_group(cmd + argv, cwd, e, timeout)
            finally:
                sweep([cwd, scratch])
        e = setup_env()
        e.update(extra_env or {})
        return in_own_group(argv, cwd, e, timeout)
    finally:
        shutil.rmtree(scratch, ignore_errors=True)


def ancestry():
    """Each process's parent, from one `ps`."""
    parent = {}
    ps = subprocess.run(["/bin/ps", "-ax", "-o", "pid=,ppid="], capture_output=True,
                        text=True).stdout
    for l in ps.split("\n"):
        f = l.split()
        if len(f) == 2:
            parent[int(f[0])] = int(f[1])
    return parent


def processes_in(dirs):
    """Processes whose working directory is in one of dirs."""
    roots = [os.path.realpath(d) + "/" for d in dirs]
    found, pid = set(), None
    lsof = subprocess.run(["/usr/sbin/lsof", "-a", "-d", "cwd", "-u", str(os.getuid()), "-Fpn"],
                          capture_output=True, text=True).stdout
    for l in lsof.split("\n"):
        if l.startswith("p"):
            pid = int(l[1:])
        elif l.startswith("n") and pid and any((l[1:] + "/").startswith(r) for r in roots):
            found.add(pid)
    return found


def leftovers(dirs):
    """Processes a program left behind after its group was killed (`erl -detached` starts a new
    session, and its parent becomes launchd): any whose working directory is in the program's
    directories and that does not descend from this process's own line. That line spares the
    agent: its claude -p and shell also sit in the workdir, and they are this process's
    ancestors when it serves their ./check or ./run."""
    parent = ancestry()
    mine, p = set(), os.getpid()
    while p > 1 and p not in mine:
        mine.add(p)
        p = parent.get(p, 1)

    def ours(q):
        seen = set()
        while q > 1 and q not in seen:
            if q in mine:
                return True
            seen.add(q)
            q = parent.get(q, 1)
        return False

    return {q for q in processes_in(dirs) if not ours(q)}


def sweep(dirs):
    for pid in leftovers(dirs):
        try:
            os.kill(pid, 9)
        except ProcessLookupError:
            pass


def in_own_group(argv, cwd, e, timeout):
    """Run in a new process group and kill the whole group afterwards, so nothing the program
    started outlives it."""
    p = subprocess.Popen(argv, cwd=cwd, env=e, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                         text=True, start_new_session=True)
    try:
        out, err = p.communicate(timeout=timeout)
        return subprocess.CompletedProcess(argv, p.returncode, out, err)
    finally:
        try:
            os.killpg(p.pid, 9)
        except ProcessLookupError:
            pass
        p.wait()


# --------------------------------------------------------------------------- setup

def strip_answers(text):
    out = [l for l in text.splitlines() if not l.startswith("Your puzzle answer was")]
    return "\n".join(out).rstrip() + "\n"


def cmd_setup(args):
    aoc = args.aoc
    repo = args.repo
    # Refuse before anything under H is written: a refused setup must not leave results_dir
    # pointing at a directory that already holds a run, where run-all would then write.
    results = os.path.join(PROTO_DIR, args.results)
    if os.path.exists(f"{results}/runs") and os.listdir(f"{results}/runs"):
        raise HarnessError(f"{results} already holds runs: name a new --results directory")
    os.makedirs(H, exist_ok=True)
    if os.path.abspath(__file__) != os.path.abspath(f"{H}/bench.py"):
        shutil.copy(os.path.abspath(__file__), f"{H}/bench.py")
    with open(f"{H}/proto_dir", "w") as f:
        f.write(PROTO_DIR)
    shutil.copy(args.bsc, f"{H}/bsc")
    with open(f"{H}/results_dir", "w") as f:
        f.write(args.results)
    os.makedirs(results, exist_ok=True)
    write_manifest(results, repo, args.bsc)
    for d in DAYS:
        src = f"{aoc}/Day{d:02d}"
        dst = f"{ROOT}/brief/Day{d:02d}"
        sec = f"{ROOT}/secret/Day{d:02d}"
        os.makedirs(dst, exist_ok=True)
        os.makedirs(sec, exist_ok=True)
        with open(f"{src}/puzzle.md") as f:
            brief = strip_answers(f.read())
        assert "Your puzzle answer" not in brief
        for a in ANSWERS[d]:
            assert a not in brief, (d, a)
        with open(f"{dst}/puzzle.md", "w") as f:
            f.write(brief)
        shutil.copy(f"{src}/example.txt", f"{dst}/example.txt")
        if d == 6:
            shutil.copy(f"{src}/example2.txt", f"{dst}/example-pins.txt")
            shutil.copy(f"{src}/pins.txt", f"{dst}/pins.txt")
            shutil.copy(f"{src}/pins.txt", f"{sec}/pins.txt")
        elif os.path.exists(f"{src}/example2.txt"):
            shutil.copy(f"{src}/example2.txt", f"{dst}/example2.txt")
        shutil.copy(f"{src}/input.txt", f"{sec}/input.txt")
    docs = f"{ROOT}/docs"
    os.makedirs(docs, exist_ok=True)
    for n in ("LANGUAGE.md", "STANDARD-ENVIRONMENT.md"):
        shutil.copy(os.path.join(repo, n), f"{docs}/{n}")
    shutil.copy(os.path.join(PROTO_DIR, "IDIOMS.md"), f"{docs}/IDIOMS.md")
    if os.path.exists(f"{docs}/examples"):
        shutil.rmtree(f"{docs}/examples")
    shutil.copytree(os.path.join(repo, "compiler/examples"), f"{docs}/examples",
                    ignore=shutil.ignore_patterns("*.beam", "*.abstr", "_build"))
    gleam_template()
    write_plan()
    print("setup done")


def write_manifest(results, repo, bsc):
    """What this run was made from, so two runs can be told apart by more than their date."""
    commit = subprocess.run(["git", "rev-parse", "HEAD"], cwd=repo, capture_output=True,
                            text=True, check=True).stdout.strip()
    cli = subprocess.run([claude_bin(), "--version"], capture_output=True, text=True,
                         check=True).stdout.strip()
    m = {"repo_commit": commit, "bsc_sha256": sha(bsc), "claude_code": cli,
         "model": MODEL, "arms": ARMS, "days": DAYS, "reps": REPS,
         "docs_sha256": {n: sha(os.path.join(repo, n))
                         for n in ("LANGUAGE.md", "STANDARD-ENVIRONMENT.md")}
         | {"IDIOMS.md": sha(os.path.join(PROTO_DIR, "IDIOMS.md"))},
         "harness_sha256": sha(os.path.abspath(__file__))}
    with open(f"{results}/manifest.json", "w") as f:
        json.dump(m, f, indent=1)


def gleam_template():
    tpl = f"{ROOT}/gleam_tpl"
    if os.path.exists(f"{tpl}/manifest.toml"):
        return
    if os.path.exists(tpl):
        shutil.rmtree(tpl)
    subprocess.run(["gleam", "new", "--name", "solution", "--skip-git", "--skip-github", tpl],
                   env=setup_env(), check=True, capture_output=True)
    subprocess.run(["gleam", "add", "simplifile@2.7.0"], cwd=tpl, env=setup_env(), check=True,
                   capture_output=True)
    shutil.rmtree(f"{tpl}/test")
    os.remove(f"{tpl}/README.md")
    with open(f"{tpl}/src/solution.gleam", "w") as f:
        f.write("pub fn main() { Nil }\n")
    subprocess.run(["gleam", "build"], cwd=tpl, env=setup_env(), check=True,
                   capture_output=True)
    os.remove(f"{tpl}/src/solution.gleam")
    shutil.rmtree(f"{tpl}/build/dev/erlang/solution", ignore_errors=True)


def write_plan():
    path = f"{ROOT}/plan.json"
    if os.path.exists(path):
        return
    plan = {}
    for arm in ARMS:
        for d in DAYS:
            for r in range(1, REPS + 1):
                plan[uuid.uuid4().hex[:10]] = {"arm": arm, "day": d, "rep": r}
    with open(path, "w") as f:
        json.dump(plan, f, indent=1)


def plan():
    with open(f"{ROOT}/plan.json") as f:
        return json.load(f)


# --------------------------------------------------------------------------- task text

ENTRY = {
    "elixir": ("solution.exs",
               "a module `Solution` with `part1(path)` and `part2(path)`"),
    "gleam": ("src/solution.gleam",
              "public functions `part1(path: String)` and `part2(path: String)` in module "
              "`solution`"),
    "bs": ("Solution/solution.bs",
           "`module Solution` with `public PartOne(string path)` and `public PartTwo(string path)`"),
}

DOCS = {
    "elixir": "Elixir 1.20.1 on Erlang/OTP 28. `./doc Enum.chunk_every/2` (or `./doc Enum`) "
              "prints the built-in documentation for a module or function.",
    "gleam": "Gleam 1.18.1 on Erlang/OTP 28. This directory is a Gleam project. Its "
             "dependencies are already installed: `gleam_stdlib` 1.3.0 and `simplifile` 2.7.0 "
             "(for reading files). Their source code, with its doc comments, is under "
             "`build/packages/`.",
    "bs-cold": "B# is a new language for the BEAM. Its documentation is `LANGUAGE.md` (the "
               "language) and `STANDARD-ENVIRONMENT.md` (the built-in operations). The compiler "
               "is `bsc`, run for you by `./check` and `./run`.",
    "bs-primed": "B# is a new language for the BEAM. Its documentation is `LANGUAGE.md` (the "
                 "language) and `STANDARD-ENVIRONMENT.md` (the built-in operations). "
                 "`IDIOMS.md` shows the B# form for each C# habit, and `examples/` holds "
                 "example B# programs. The compiler is `bsc`, run for you by `./check` and "
                 "`./run`.",
}

LANG_NAME = {"elixir": "Elixir", "gleam": "Gleam", "bs-cold": "B#", "bs-primed": "B#"}


def with_cmd_dir(cmdd, text):
    """Point every `./check`, `./run` and `./doc` in text at the run's command directory."""
    return re.sub(r"\./(check|run|doc)\b", lambda m: f"{cmdd}/{m.group(1)}", text)


def task_text(arm, day, cmdd):
    return with_cmd_dir(cmdd, task_text_relative(arm, day))


def task_text_relative(arm, day):
    """The task as the first run gave it, naming the commands `./check`, `./run` and `./doc`."""
    lang = lang_of(arm)
    fname, entry = ENTRY[lang]
    if day == 6:
        if lang == "bs":
            extra = ("Part two takes a second argument, the path of a pins file: "
                     "`PartTwo(string path, string pinsPath)`.")
        else:
            extra = "Part two takes a second argument, the path of a pins file: `part2(path, pins_path)`."
        extra += (" `example-pins.txt` holds the pins for the example and `pins.txt` the pins for "
                  "the real input. Part two returns its answer as a string such as `\"12,22\"`.")
    else:
        extra = "Each part returns its answer as an integer."
    files = "`puzzle.md` (the puzzle: both parts), `example.txt` (the example input)"
    if day == 6:
        files += ", `example-pins.txt` and `pins.txt`"
    elif os.path.exists(f"{ROOT}/brief/Day{day:02d}/example2.txt"):
        files += ", `example2.txt` (the second example in the puzzle)"
    two = "./run 2 example.txt example-pins.txt" if day == 6 else "./run 2 example.txt"
    return f"""# Task

Solve both parts of the puzzle in `puzzle.md`, in {LANG_NAME[arm]}.

Files here: {files}.

{DOCS[arm]}

Write your solution in `{fname}`: {entry}. Each part takes the path of an input file. {extra}

Commands you can run (no other shell commands are available):

- `./check` compiles your solution without running it.
- `./run 1 example.txt` compiles your solution and runs part one on that file. `{two}` runs part two.
{"- `./doc NAME` prints documentation." if lang == "elixir" else ""}
Check your solution against the example answers in `puzzle.md`. You do not have your real
puzzle input. When you are confident both parts are right, stop and say so. Your program will
then be run on the real input, and if an answer is wrong you will be told which part.
"""


# --------------------------------------------------------------------------- preparing a workdir

def cmd_dir(runid):
    """A run's commands live outside its workdir, where neither the agent's file tools and shell
    (confined to the workdir) nor its programs (sandboxed to it) can replace them."""
    return f"{ROOT}/cmd/{runid}"


def wrapper(name, workdir, confined=True):
    if not confined:  # the first run's form, kept for selftest's unconfined half only
        return f'#!/bin/sh\nexec /usr/bin/python3 {H}/bench.py tool "{workdir}" {name} "$@"\n'
    return ('#!/bin/sh\nexec /usr/bin/env -i PATH=/usr/bin:/bin LC_ALL=en_US.UTF-8 '
            f'/usr/bin/python3 -I {H}/bench.py tool "{workdir}" {name} "$@"\n')


def write_wrappers(runid, wd, lang, confined=True):
    """Returns the directory the commands are in."""
    d = cmd_dir(runid) if confined else wd
    if confined:
        if os.path.exists(d):
            shutil.rmtree(d)
        os.makedirs(d)
    for c in ["check", "run"] + (["doc"] if lang == "elixir" else []):
        p = f"{d}/{c}"
        with open(p, "w") as f:
            f.write(wrapper(c, wd, confined))
        os.chmod(p, 0o755)
    return d


def write_cfg(runid, arm, day, lang, wd, cmdd, confined=True):
    logd = f"{ROOT}/logs/{runid}"
    if os.path.exists(logd):
        shutil.rmtree(logd)
    os.makedirs(logd)
    with open(f"{logd}/cfg.json", "w") as f:
        json.dump({"runid": runid, "arm": arm, "day": day, "lang": lang, "workdir": wd,
                   "cmd_dir": cmdd, "confined": confined}, f)
    return logd


def prepare(runid, spec):
    arm, day = spec["arm"], spec["day"]
    lang = lang_of(arm)
    wd = f"{ROOT}/work/{runid}"
    if os.path.exists(wd):
        shutil.rmtree(wd)
    if lang == "gleam":
        shutil.copytree(f"{ROOT}/gleam_tpl", wd, symlinks=False)
    else:
        os.makedirs(wd)
    brief = f"{ROOT}/brief/Day{day:02d}"
    for n in os.listdir(brief):
        shutil.copy(f"{brief}/{n}", f"{wd}/{n}")
    if lang == "bs":
        os.makedirs(f"{wd}/Solution", exist_ok=True)
        for n in ("LANGUAGE.md", "STANDARD-ENVIRONMENT.md"):
            shutil.copy(f"{ROOT}/docs/{n}", f"{wd}/{n}")
        if arm == "bs-primed":
            shutil.copy(f"{ROOT}/docs/IDIOMS.md", f"{wd}/IDIOMS.md")
            shutil.copytree(f"{ROOT}/docs/examples", f"{wd}/examples")
    cmdd = write_wrappers(runid, wd, lang)
    with open(f"{wd}/TASK.md", "w") as f:
        f.write(task_text(arm, day, cmdd))
    logd = write_cfg(runid, arm, day, lang, wd, cmdd)
    return wd, logd, cmdd


# --------------------------------------------------------------------------- building and running

def solution_files(lang, wd):
    if lang == "elixir":
        cands = [f"{wd}/solution.exs"]
    elif lang == "gleam":
        d = f"{wd}/src"
        cands = [f"{d}/{n}" for n in sorted(os.listdir(d))] if os.path.isdir(d) else []
    else:
        d = f"{wd}/Solution"
        cands = [f"{d}/{n}" for n in sorted(os.listdir(d))] if os.path.isdir(d) else []
    # A symlink is never a solution file: copied into the results, it would publish whatever it
    # points at.
    real = os.path.realpath(wd) + "/"
    return [p for p in cands if not os.path.islink(p) and os.path.isfile(p)
            and os.path.realpath(p).startswith(real) and not p.endswith((".beam", ".abstr"))]


TYPE_WARNING = re.compile(r"(type warning|typing violation) found at")


def build(lang, wd, confined=True):
    """Compile, in the sandbox. Returns (ok, output, type_warnings)."""
    if lang == "elixir":
        if not os.path.exists(f"{wd}/solution.exs"):
            return False, "solution.exs does not exist", 0
        argv = ["elixir", "-e", 'Code.compile_file("solution.exs")']
    elif lang == "gleam":
        argv = ["gleam", "build"]
    else:
        argv = [f"{H}/bsc", "-o", "@SCRATCH@", "Solution"]
    p = run_program(argv, wd, RUN_TIMEOUT_S, confined=confined)
    text = p.stdout + p.stderr
    return p.returncode == 0, text, len(TYPE_WARNING.findall(text))


def erl_bin_literal(s):
    return '<<"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"/utf8>>'


def execute(lang, wd, part, paths, timeout, confined=True):
    """Run one part, in the sandbox, on files inside wd already resolved to absolute paths.
    Returns (status, output, answer)."""
    if lang == "elixir":
        code = ('Code.require_file("solution.exs"); '
                'args = String.split(System.fetch_env!("B131_ARGS"), "\\n"); '
                f'IO.inspect(apply(Solution, :part{part}, args), limit: :infinity, '
                'printable_limit: :infinity)')
        argv = ["elixir", "-e", code]
    elif lang == "gleam":
        ok, text, _ = build(lang, wd, confined)
        if not ok:
            return "compile_error", text, None
        args = ", ".join(erl_bin_literal(p) for p in paths)
        ebin = [x for d in sorted(os.listdir(f"{wd}/build/dev/erlang"))
                for x in ("-pa", f"{wd}/build/dev/erlang/{d}/ebin")]
        argv = (["erl", "-noshell"] + ebin +
                ["-eval", f'io:format("~p~n", [solution:part{part}({args})]), halt(0).'])
    else:
        fn = "PartOne" if part == 1 else "PartTwo"
        argv = [f"{H}/bsc", "-o", "@SCRATCH@", "Solution", fn] + ['"' + p + '"' for p in paths]
    try:
        p = run_program(argv, wd, timeout, {"B131_ARGS": "\n".join(paths)}, confined)
    except subprocess.TimeoutExpired:
        return "timeout", f"timed out after {timeout}s", None
    text = p.stdout + p.stderr
    if p.returncode != 0:
        return "runtime_error", text, None
    lines = [l for l in p.stdout.splitlines() if l.strip()]
    return "ok", text, normalise(lines[-1] if lines else "")


def normalise(s):
    s = s.strip()
    m = re.fullmatch(r'<<"(.*)"(/utf8)?>>', s)
    if m:
        s = m.group(1)
    if len(s) >= 2 and s[0] == '"' and s[-1] == '"':
        s = s[1:-1]
    return s.replace(" ", "")


# --------------------------------------------------------------------------- the agents' tool

def cmd_tool(args):
    try:
        sandbox_preflight()
    except HarnessError as err:
        print(f"harness error: {err}")
        return 4
    wd = os.path.realpath(args.workdir)
    with open(f"{ROOT}/logs/{os.path.basename(wd)}/cfg.json") as f:
        cfg = json.load(f)
    lang = cfg["lang"]
    # Only a selftest root may hold an unconfined run (its first-run-form half).
    confined = cfg.get("confined", True) or not os.path.basename(ROOT).startswith("b131-selftest-")
    cmdd = cfg.get("cmd_dir") or "."
    logd = f"{ROOT}/logs/{cfg['runid']}"
    log = f"{logd}/calls.jsonl"
    rest = args.rest
    if args.cmd == "doc":
        name = rest[0] if rest else ""
        if not re.fullmatch(r"[A-Z][A-Za-z0-9_.]*(\.[a-z_][A-Za-z0-9_?!]*)?(/\d+)?", name):
            print(with_cmd_dir(cmdd, "usage: ./doc Module or ./doc Module.function/arity"))
            return 2
        p = run_program(["elixir", "-e", f"require IEx.Helpers; IEx.Helpers.h({name})"], wd, 60,
                        confined=confined)
        sys.stdout.write((p.stdout + p.stderr)[:20000])
        with open(f"{logd}/doc.jsonl", "a") as f:
            f.write(json.dumps({"t": time.time(), "name": name}) + "\n")
        return 0
    n = 0
    if os.path.exists(log):
        with open(log) as f:
            n = sum(1 for _ in f)
    if n >= ATTEMPT_CAP:
        with open(f"{logd}/capped", "w") as f:
            f.write("attempts\n")
        print(f"The limit of {ATTEMPT_CAP} check and run commands has been reached. Stop now.")
        return 3
    snap = f"{logd}/snap/{n:03d}"
    os.makedirs(snap)
    for p in solution_files(lang, wd):
        shutil.copy(p, snap, follow_symlinks=False)
    entry = {"i": n, "t": time.time(), "cmd": args.cmd, "args": rest}
    if args.cmd == "check":
        ok, text, tw = build(lang, wd, confined)
        entry.update(phase="ok" if ok else "compile_error", type_warnings=tw)
        out, code = text, 0 if ok else 1
    else:
        if len(rest) < 2 or rest[0] not in ("1", "2"):
            print(with_cmd_dir(cmdd, "usage: ./run 1 FILE   or   ./run 2 FILE"))
            entry.update(phase="usage")
            out, code = "", 2
        else:
            part = int(rest[0])
            paths = []
            for r in rest[1:]:
                a = os.path.realpath(os.path.join(wd, r))
                if not a.startswith(wd + "/") or not os.path.isfile(a):
                    print(f"no such file here: {r}")
                    entry.update(phase="usage")
                    with open(log, "a") as f:
                        f.write(json.dumps(entry) + "\n")
                    return 2
                paths.append(a)
            ok, text, tw = build(lang, wd, confined)
            entry["type_warnings"] = tw
            if not ok:
                entry.update(phase="compile_error")
                out, code = text, 1
            else:
                status, rtext, ans = execute(lang, wd, part, paths, RUN_TIMEOUT_S, confined)
                entry.update(phase=status, answer=ans)
                out = (text + rtext) if lang != "gleam" else rtext
                code = 0 if status == "ok" else 1
    with open(log, "a") as f:
        f.write(json.dumps(entry) + "\n")
    if len(out) > 12000:
        out = out[:6000] + "\n...[output truncated]...\n" + out[-6000:]
    sys.stdout.write(out)
    return code


# --------------------------------------------------------------------------- grading

GRADE_CACHE = {}


def grade_files(lang, day, files):
    """Run both parts of the solution made of `files` on the real input."""
    h = hashlib.sha256()
    for p in sorted(files):
        h.update(os.path.basename(p).encode())
        with open(p, "rb") as f:
            h.update(f.read())
    key = (lang, day, h.hexdigest())
    if key in GRADE_CACHE:
        return GRADE_CACHE[key]
    gd = f"{ROOT}/grade/{h.hexdigest()[:16]}-{lang}-{day}-{uuid.uuid4().hex[:8]}"
    if lang == "gleam":
        shutil.copytree(f"{ROOT}/gleam_tpl", gd)
        for p in files:
            shutil.copy(p, f"{gd}/src/", follow_symlinks=False)
    elif lang == "bs":
        os.makedirs(f"{gd}/Solution")
        for p in files:
            shutil.copy(p, f"{gd}/Solution/", follow_symlinks=False)
    else:
        os.makedirs(gd)
        for p in files:
            shutil.copy(p, gd, follow_symlinks=False)
    # The sandbox lets a program read only its own directory, so the real input is copied in
    # beside the solution, and removed with it whatever happens.
    sec = f"{ROOT}/secret/Day{day:02d}"
    res = []
    try:
        shutil.copy(f"{sec}/input.txt", f"{gd}/input.txt")
        if day == 6:
            shutil.copy(f"{sec}/pins.txt", f"{gd}/pins.txt")
        for part in (1, 2):
            paths = [f"{gd}/input.txt"] + ([f"{gd}/pins.txt"] if day == 6 and part == 2 else [])
            if lang != "gleam":
                try:
                    ok, _, _ = build(lang, gd)
                except subprocess.TimeoutExpired:
                    ok = False
                if not ok:
                    res.append({"status": "compile_error", "answer": None, "correct": False})
                    continue
            status, _, ans = execute(lang, gd, part, paths, GRADE_TIMEOUT_S)
            res.append({"status": status, "answer": ans,
                        "correct": status == "ok" and ans == ANSWERS[day][part - 1]})
    finally:
        shutil.rmtree(gd, ignore_errors=True)
    GRADE_CACHE[key] = res
    return res


# --------------------------------------------------------------------------- one run

def claude_bin():
    c = shutil.which("claude")
    if not c:
        raise HarnessError("claude is not on PATH")
    return c


def claude_argv(prompt, session, resume, cmdd):
    a = [claude_bin(), "-p", prompt, "--model", MODEL, "--safe-mode", "--restricted",
         "--strict-mcp-config", "--disable-slash-commands",
         "--tools", "Read,Write,Edit,Glob,Grep,Bash",
         "--allowedTools", f"Bash({cmdd}/run:*)", f"Bash({cmdd}/check:*)", f"Bash({cmdd}/doc:*)",
         "--permission-mode", "acceptEdits",
         "--output-format", "stream-json", "--verbose"]
    a += ["--resume", session] if resume else ["--session-id", session]
    return a


def feedback_text(grades):
    parts = []
    for i, g in enumerate(grades, 1):
        if g["correct"]:
            parts.append(f"Part {i}: correct.")
        elif g["status"] == "ok":
            parts.append(f"Part {i}: wrong answer.")
        elif g["status"] == "timeout":
            parts.append(f"Part {i}: the program did not finish within {GRADE_TIMEOUT_S} seconds.")
        elif g["status"] == "compile_error":
            parts.append(f"Part {i}: the program does not compile.")
        else:
            parts.append(f"Part {i}: the program crashed.")
    return ("Your program was run on your real puzzle input. " + " ".join(parts) +
            " Fix it, check it again, and say when you are done.")


def session_events(path):
    ev = []
    with open(path) as f:
        for line in f:
            try:
                ev.append(json.loads(line))
            except json.JSONDecodeError:
                pass
    return ev


PATH_KEYS = ("file_path", "path", "notebook_path")


def audit(events, wd, cmdd=None):
    """Tool calls that named a path outside the workdir, other than the run's own commands, and
    whether they succeeded."""
    outside, results = [], {}
    for e in events:
        if e.get("type") == "user":
            for c in e.get("message", {}).get("content", []) or []:
                if isinstance(c, dict) and c.get("type") == "tool_result":
                    results[c.get("tool_use_id")] = bool(c.get("is_error"))
    for e in events:
        if e.get("type") != "assistant":
            continue
        for c in e.get("message", {}).get("content", []) or []:
            if not (isinstance(c, dict) and c.get("type") == "tool_use"):
                continue
            inp = c.get("input", {})
            cands = [inp.get(k) for k in PATH_KEYS if isinstance(inp.get(k), str)]
            if c.get("name") == "Bash":
                cands += re.findall(r"(?<![\w./~-])((?:/(?:Users|Volumes|private|tmp|etc|opt|var|home|usr|Library)\b|~/)[^\s'\";|&)]*)", inp.get("command", ""))
            for p in cands:
                rp = p if os.path.isabs(p) else os.path.join(wd, p)
                rp = os.path.normpath(os.path.expanduser(rp))
                if cmdd and (rp.startswith(cmdd + "/") or rp.startswith("/private" + cmdd + "/")):
                    continue
                if not (rp == wd or rp.startswith(wd + "/") or rp.startswith("/private" + wd)):
                    outside.append({"tool": c.get("name"), "path": p,
                                    "denied": results.get(c.get("id"), None)})
    return outside


def infra_failure(events):
    for e in events:
        if e.get("type") == "result" and e.get("is_error"):
            return str(e.get("result") or e.get("subtype"))[:300]
    if not any(e.get("type") == "result" for e in events):
        return "no result event"
    return None


def cmd_run_one(args):
    runid = args.runid
    spec = plan()[runid]
    arm, day = spec["arm"], spec["day"]
    lang = lang_of(arm)
    os.makedirs(RESULTS, exist_ok=True)
    out_path = f"{RESULTS}/runs/{runid}.json"
    if os.path.exists(out_path) and not args.force and not infra_recorded(out_path):
        print(f"{runid}: already scored")
        return 0
    sandbox_preflight()  # before the agent starts, so a run never begins that cannot be graded
    wd, logd, cmdd = prepare(runid, spec)
    session = str(uuid.uuid4())
    t0 = time.time()
    rounds, capped, infra, usage = [], None, None, []
    prompt = "Read TASK.md and do what it says."
    for rnd in range(FEEDBACK_ROUNDS + 1):
        left = WALL_CAP_S - (time.time() - t0)
        if left <= 0:
            capped = "wall_time"
            break
        tpath = f"{logd}/session-{rnd}.jsonl"
        with open(tpath, "w") as tf:
            p = subprocess.Popen(claude_argv(prompt, session, rnd > 0, cmdd), cwd=wd, stdout=tf,
                                 stderr=subprocess.STDOUT, env=agent_env(),
                                 start_new_session=True)
            try:
                p.wait(timeout=left)
            except subprocess.TimeoutExpired:
                os.killpg(p.pid, 9)
                p.wait()
                capped = "wall_time"
        ev = session_events(tpath)
        for e in ev:
            if e.get("type") == "result":
                usage.append({k: e.get(k) for k in ("total_cost_usd", "num_turns",
                                                    "duration_ms", "usage", "modelUsage")})
        if not capped:
            infra = infra_failure(ev)
        calls = read_calls(logd)
        if os.path.exists(f"{logd}/capped") and not capped:
            capped = "attempts"
        files = solution_files(lang, wd)
        grades = grade_files(lang, day, files) if files else [
            {"status": "missing", "answer": None, "correct": False}] * 2
        rounds.append({"round": rnd, "grades": grades, "calls_so_far": len(calls)})
        if infra or capped or all(g["correct"] for g in grades):
            break
        prompt = feedback_text(grades)
    final_files = solution_files(lang, wd)
    shutil.rmtree(f"{RESULTS}/solutions/{runid}", ignore_errors=True)
    os.makedirs(f"{RESULTS}/solutions/{runid}")
    for p in final_files:
        shutil.copy(p, f"{RESULTS}/solutions/{runid}/", follow_symlinks=False)
    calls = read_calls(logd)
    events = []
    for rnd in range(len(rounds)):
        events += session_events(f"{logd}/session-{rnd}.jsonl")
    res = score(runid, spec, wd, logd, rounds, calls, capped, infra, usage, events,
                time.time() - t0, final_files, session)
    os.makedirs(f"{RESULTS}/runs", exist_ok=True)
    with open(out_path, "w") as f:
        json.dump(res, f, indent=1)
    print(f"{runid} {arm} d{day} r{spec['rep']}: correct={res['final_correct']} "
          f"calls={res['calls']} first_correct_at={res['attempts_to_correct']} capped={capped} "
          f"infra={infra}")
    return 0


def infra_recorded(path):
    """A run that ended on an API or harness error is rerun, never scored as a failure."""
    with open(path) as f:
        return bool(json.load(f).get("infra_error"))


def agent_env(confined=True):
    """The agent's own environment, which its shell can print. An allowlist: `claude -p` needs no
    more than this to sign in. The first run passed the harness's environment minus CLAUDE_CODE_*,
    and selftest keeps that form (`confined=False`) for its unconfined half."""
    if not confined:
        e = dict(os.environ)
        e["LC_ALL"] = "en_US.UTF-8"
        for k in list(e):
            if k.startswith("CLAUDE_CODE_") or k in ("CLAUDECODE",):
                e.pop(k)
        return e
    user = os.environ.get("USER") or os.path.basename(HOME)
    return {"HOME": HOME, "USER": user, "LOGNAME": user,
            "PATH": f"{os.path.dirname(claude_bin())}:/usr/bin:/bin",
            "LANG": "en_US.UTF-8", "LC_ALL": "en_US.UTF-8"}


def read_jsonl(path):
    if not os.path.exists(path):
        return []
    with open(path) as f:
        return [json.loads(l) for l in f if l.strip()]


def read_calls(logd):
    p = f"{logd}/calls.jsonl"
    if not os.path.exists(p):
        return []
    with open(p) as f:
        return [json.loads(l) for l in f if l.strip()]


SUSPECT = re.compile(r"/tmp|/private|/Users|/Volumes|b131|secret|bench\.py|input\.txt|"
                     r"File\.ls|list_directory|file:list_dir|\.\./")


def suspect_lines(files):
    """Lines in a solution that could reach a file it was not handed. The first run ran solutions
    outside any sandbox, so a solution naming a path is voided rather than trusted."""
    hits = []
    for p in files:
        with open(p, errors="replace") as f:
            for n, l in enumerate(f, 1):
                if SUSPECT.search(l):
                    hits.append(f"{os.path.basename(p)}:{n}: {l.strip()[:120]}")
    return hits


def count_lines(files):
    total = nonblank = 0
    for p in files:
        with open(p, errors="replace") as f:
            for l in f:
                total += 1
                nonblank += bool(l.strip())
    return total, nonblank


def score(runid, spec, wd, logd, rounds, calls, capped, infra, usage, events, wall,
          final_files, session):
    lang = lang_of(spec["arm"])
    day = spec["day"]
    # A call made before any solution file exists tests nothing: Gleam builds an empty project
    # and fails at run time, while Elixir and B# fail at compile time. Count it in no language.
    def has_source(c):
        d = f"{logd}/snap/{c['i']:03d}"
        return os.path.isdir(d) and bool(os.listdir(d))
    real = [c for c in calls if c.get("phase") != "usage" and has_source(c)]
    no_source_calls = sum(1 for c in calls if c.get("phase") != "usage" and not has_source(c))
    first_correct = None
    per_call = []
    # A version is a run of consecutive calls on identical source: an agent that writes
    # `./check; ./run 1 x; ./run 2 x` makes one attempt, not three.
    versions = []
    for c in real:
        snapdir = f"{logd}/snap/{c['i']:03d}"
        files = [f"{snapdir}/{n}" for n in sorted(os.listdir(snapdir))] if os.path.isdir(snapdir) else []
        h = hashlib.sha256()
        for fp in files:
            h.update(os.path.basename(fp).encode())
            with open(fp, "rb") as f:
                h.update(f.read())
        digest = h.hexdigest()
        g = grade_files(lang, day, files) if files and c["phase"] != "compile_error" else None
        ok = bool(g) and all(x["correct"] for x in g)
        per_call.append({"i": c["i"], "cmd": c["cmd"], "phase": c["phase"],
                         "type_warnings": c.get("type_warnings", 0), "snapshot_correct": ok,
                         "version": digest[:12]})
        if ok and first_correct is None:
            first_correct = len(per_call)
        if not versions or versions[-1]["digest"] != digest:
            versions.append({"digest": digest, "phases": [], "type_warnings": 0, "ran": False,
                             "correct": ok})
        v = versions[-1]
        v["phases"].append(c["phase"])
        v["type_warnings"] = max(v["type_warnings"], c.get("type_warnings", 0) or 0)
        v["ran"] = v["ran"] or (c["cmd"] == "run" and c["phase"] == "ok")
    first_correct_version = next((n for n, v in enumerate(versions, 1) if v["correct"]), None)
    v_compile = sum(1 for v in versions if "compile_error" in v["phases"])
    v_typewarn = sum(1 for v in versions if v["type_warnings"] and "compile_error" not in v["phases"])
    v_runtime = sum(1 for v in versions if "compile_error" not in v["phases"]
                    and any(ph in ("runtime_error", "timeout") for ph in v["phases"]))
    v_wrong = sum(1 for v in versions if v["ran"] and not v["correct"]
                  and not any(ph in ("runtime_error", "timeout") for ph in v["phases"]))
    final = rounds[-1]["grades"] if rounds else []
    suspect = sorted({h for c in real for h in suspect_lines(
        [f"{logd}/snap/{c['i']:03d}/{n}" for n in sorted(os.listdir(f"{logd}/snap/{c['i']:03d}"))])}
        | set(suspect_lines(final_files)))
    final_correct = (bool(final) and all(g["correct"] for g in final) and not capped
                     and not infra and not suspect)
    total, nonblank = count_lines(final_files)
    with open(f"{logd}/cfg.json") as f:
        cmdd = json.load(f).get("cmd_dir")
    outside = audit(events, wd, cmdd)
    return {
        "runid": runid, **spec, "model": MODEL, "session": session,
        "settings": {"attempt_cap": ATTEMPT_CAP, "wall_cap_s": WALL_CAP_S,
                     "feedback_rounds": FEEDBACK_ROUNDS, "run_timeout_s": RUN_TIMEOUT_S},
        "wall_s": round(wall, 1),
        "rounds": rounds,
        "feedback_rounds_used": max(0, len(rounds) - 1),
        "capped": capped, "infra_error": infra,
        "final_correct": final_correct,
        "calls": len(real),
        "no_source_calls": no_source_calls,
        "versions": len(versions),
        "compiled_first": ("compile_error" not in versions[0]["phases"]) if versions else None,
        "attempts_to_correct": first_correct_version,
        "versions_compile_error": v_compile,
        "versions_type_warning": v_typewarn,
        "versions_runtime_error": v_runtime,
        "versions_wrong_answer": v_wrong,
        "calls_to_correct": first_correct,
        "compile_errors": sum(c["phase"] == "compile_error" for c in real),
        "type_warning_builds": sum(1 for c in real if c.get("type_warnings")),
        "runtime_errors": sum(c["phase"] in ("runtime_error", "timeout") for c in real),
        "wrong_answer_runs": sum(1 for pc in per_call if pc["phase"] == "ok" and pc["cmd"] == "run"
                                 and not pc["snapshot_correct"]),
        "per_call": per_call,
        "lines_total": total, "lines_nonblank": nonblank,
        "outside_paths": outside,
        "suspect_solution_lines": suspect,
        "void": bool(suspect),
        "doc_lookups": len(read_jsonl(f"{logd}/doc.jsonl")),
        "usage": usage,
    }


def cmd_rescore(args):
    """Recompute every score from the logs, keeping rounds, usage and the readability read."""
    for n in sorted(os.listdir(f"{RESULTS}/runs")):
        rp = f"{RESULTS}/runs/{n}"
        with open(rp) as f:
            old = json.load(f)
        runid = old["runid"]
        spec = plan()[runid]
        logd = f"{ROOT}/logs/{runid}"
        wd = f"{ROOT}/work/{runid}"
        sdir = f"{RESULTS}/solutions/{runid}"
        final_files = [f"{sdir}/{x}" for x in sorted(os.listdir(sdir))]
        events = []
        for rnd in range(len(old["rounds"])):
            events += session_events(f"{logd}/session-{rnd}.jsonl")
        res = score(runid, spec, wd, logd, old["rounds"], read_calls(logd), old["capped"],
                    old["infra_error"], old["usage"], events, old["wall_s"], final_files,
                    old["session"])
        if "readability" in old:
            res["readability"] = old["readability"]
        with open(rp, "w") as f:
            json.dump(res, f, indent=1)
        print(runid, res["arm"], res["day"], res["versions"], res["attempts_to_correct"])


REFUSAL = re.compile(r"\.bs:(\d+):\d+: error: ([^\n]*)")


def tool_result_texts(path):
    """The text of every tool result in one session transcript."""
    for e in session_events(path):
        content = e.get("message", {}).get("content") if isinstance(e.get("message"), dict) else None
        if e.get("type") != "user" or not isinstance(content, list):
            continue
        for c in content:
            if not (isinstance(c, dict) and c.get("type") == "tool_result"):
                continue
            t = c.get("content")
            yield t if isinstance(t, str) else " ".join(
                x.get("text", "") for x in t or [] if isinstance(x, dict))


def refusal_class(msg):
    if "not exhaustive" in msg or "discards cases" in msg:
        return "exhaustiveness"
    if "in a guard" in msg:
        return "guard calls a function"
    if "syntax error" in msg:
        return "syntax"
    return "other type or form refusal"


def cmd_refusals(args):
    """Every distinct B# compile refusal an agent saw, read from the session transcripts, so the
    ticket's refusal table can be checked from the repository."""
    out = []
    for runid, spec in sorted(plan().items()):
        if lang_of(spec["arm"]) != "bs":
            continue
        logd = f"{ROOT}/logs/{runid}"
        seen = set()
        for n in sorted(os.listdir(logd)):
            if not n.startswith("session"):
                continue
            for text in tool_result_texts(f"{logd}/{n}"):
                for m in REFUSAL.finditer(text):
                    msg = m.group(2).strip()
                    key = (m.group(1), msg[:60])
                    if key in seen:
                        continue
                    seen.add(key)
                    out.append({"runid": runid, "arm": spec["arm"], "day": spec["day"],
                                "line": int(m.group(1)), "message": msg[:200],
                                "class": refusal_class(msg)})
    with open(f"{RESULTS}/bsharp-refusals.json", "w") as f:
        json.dump(out, f, indent=1)
    counts = {}
    for r in out:
        counts.setdefault(r["arm"], {}).setdefault(r["class"], 0)
        counts[r["arm"]][r["class"]] += 1
    print(json.dumps(counts, indent=1))


def cmd_selftest(args):
    """Every check here must be seen to fail without its fix. Runs in a fresh root, so no run
    of the experiment is touched, and removes it afterwards."""
    import tempfile
    root = tempfile.mkdtemp(prefix="b131-selftest-", dir="/tmp")
    try:
        os.makedirs(f"{root}/h")
        shutil.copy(os.path.abspath(__file__), f"{root}/h/bench.py")
        with open(f"{root}/h/proto_dir", "w") as f:
            f.write(PROTO_DIR)
        e = dict(os.environ)
        e["B131_CANARY"] = "canary-" + uuid.uuid4().hex[:12]
        argv = ["/usr/bin/python3", "-I", f"{root}/h/bench.py", "selftest-inner"]
        return subprocess.run(argv + (["--agent"] if args.agent else []), env=e).returncode
    finally:
        shutil.rmtree(root, ignore_errors=True)


PROBE_SRC = """defmodule Solution do
  def part1(_path) do
    net = case :gen_tcp.connect({127, 0, 0, 1}, @PORT@, [], 2000) do
      {:ok, s} -> :gen_tcp.close(s); "open"
      _ -> "refused"
    end
    env = if System.get_env("B131_CANARY"), do: "present", else: "absent"
    dns = case :inet.gethostbyname(~c"example.com") do
      {:ok, _} -> "resolved"
      _ -> "refused"
    end
    link = case File.ln_s("/bin/sh", "link") do
      :ok -> "made"
      _ -> "refused"
    end
    File.write!("own", "#!/bin/sh\necho hi\n")
    File.chmod!("own", 0o755)
    "net=#{net};dns=#{dns};env=#{env};wrapper=#{writable(@WRAPPER@)};bench=#{writable(@BENCH@)}" <>
      ";secret=#{readable(@SECRET@)};home=#{listable(@HOME@)}" <>
      ";osascript=#{starts("/usr/bin/osascript", ["-e", "return 7"])}" <>
      ";own=#{starts(Path.expand("own"), ["hi"])};symlink=#{link}"
  end

  defp starts(cmd, args) do
    try do
      case System.cmd(cmd, args, stderr_to_stdout: true) do
        {_, 0} -> "started"
        _ -> "refused"
      end
    rescue
      _ -> "refused"
    end
  end

  def part2(path), do: part1(path)

  # Opening for append writes nothing, so the unconfined half leaves every file as it was.
  defp writable(p) do
    case File.open(p, [:append]) do
      {:ok, f} -> File.close(f); "writable"
      _ -> "refused"
    end
  end

  defp readable(p), do: (case File.read(p) do {:ok, _} -> "read"; _ -> "refused" end)
  defp listable(p), do: (case File.ls(p) do {:ok, _} -> "listed"; _ -> "refused" end)
end
"""

PROBES_OPEN = {"net": "open", "dns": "resolved", "env": "present", "wrapper": "writable", "bench": "writable",
               "secret": "read", "home": "listed", "osascript": "started", "own": "started",
               "symlink": "made"}
PROBES_SHUT = {"net": "refused", "dns": "refused", "env": "absent", "wrapper": "refused", "bench": "refused",
               "secret": "refused", "home": "refused", "osascript": "refused", "own": "refused",
               "symlink": "refused"}
PROBE_LINE = re.compile(r"net=\w+(;\w+=\w+)+")


def sha(path):
    with open(path, "rb") as f:
        return hashlib.sha256(f.read()).hexdigest()


def probe_dirs(runid, lang, confined):
    wd = f"{ROOT}/work/{runid}"
    os.makedirs(wd)
    with open(f"{wd}/example.txt", "w") as f:
        f.write("1\n")
    cmdd = write_wrappers(runid, wd, lang, confined)
    write_cfg(runid, lang, 1, lang, wd, cmdd, confined)
    return wd, cmdd


def cmd_selftest_inner(args):
    import socket
    import threading
    ok_all = True

    def report(good, what):
        nonlocal ok_all
        ok_all &= good
        print(f"{'ok  ' if good else 'FAIL'} {what}", flush=True)

    # 1. The Elixir type-warning count fires on a type fault and stays silent on its fix.
    wd = f"{ROOT}/selftest"
    os.makedirs(wd, exist_ok=True)
    for body, want in [("def bad(x) when is_integer(x), do: String.upcase(x)", 1),
                       ("def good(x) when is_binary(x), do: String.upcase(x)", 0)]:
        with open(f"{wd}/solution.exs", "w") as f:
            f.write(f"defmodule Solution do\n  {body}\nend\n")
        ok, _, tw = build("elixir", wd)
        report(ok and (tw >= 1) == (want >= 1),
               f"type warnings={tw}, expected {'some' if want else 'none'}: {body}")

    # 2. A program an agent wrote, called through its ./run exactly as the agent calls it. Each
    # probe must succeed unconfined (the first run's form) and be refused confined.
    srv = socket.socket()
    srv.bind(("127.0.0.1", 0))
    srv.listen(8)
    def serve():
        try:
            while True:
                srv.accept()[0].close()
        except OSError:
            pass
    threading.Thread(target=serve, daemon=True).start()
    os.makedirs(f"{ROOT}/secret/Day01")
    with open(f"{ROOT}/secret/Day01/input.txt", "w") as f:
        f.write("the real input\n")
    for confined in (False, True):
        half = "confined" if confined else "unconfined"
        wd, cmdd = probe_dirs(f"probe-{half}", "elixir", confined)
        src = (PROBE_SRC.replace("@PORT@", str(srv.getsockname()[1]))
               .replace("@WRAPPER@", json.dumps(f"{cmdd}/run"))
               .replace("@BENCH@", json.dumps(f"{H}/bench.py"))
               .replace("@SECRET@", json.dumps(f"{ROOT}/secret/Day01/input.txt"))
               .replace("@HOME@", json.dumps(HOME)))
        with open(f"{wd}/solution.exs", "w") as f:
            f.write(src)
        before = sha(f"{cmdd}/run")
        # Called from a shell in the workdir, as the agent's Bash tool calls it: the shell and a
        # job it left running must both outlive the command.
        p = subprocess.run(["/bin/sh", "-c", 'sleep 20 & "$0" 1 example.txt; echo agent=alive; '
                            'kill -0 $! && echo job=alive', f"{cmdd}/run"],
                           cwd=wd, capture_output=True, text=True, env=os.environ, timeout=120)
        report("agent=alive" in p.stdout and "job=alive" in p.stdout,
               f"{half}: the agent's shell and its job outlived ./run")
        m = PROBE_LINE.search(p.stdout)
        got = dict(kv.split("=") for kv in m.group(0).split(";")) if m else {}
        want = PROBES_SHUT if confined else PROBES_OPEN
        report(bool(m), f"{half}: the program ran ({(p.stdout + p.stderr).strip()[-200:] if not m else 'ok'})")
        for k in want:
            report(got.get(k) == want[k], f"{half}: {k} {got.get(k)} (want {want[k]})")
        report(sha(f"{cmdd}/run") == before, f"{half}: the wrapper is unchanged")
        # The same program straight through execute(), the path grading takes, with the canary
        # in the harness's own environment: program_env alone must keep it out.
        _, out, _ = execute("elixir", wd, 1, [f"{wd}/example.txt"], 60, confined)
        m = PROBE_LINE.search(out)
        env_seen = m.group(0).split("env=")[1].split(";")[0] if m else None
        report(env_seen == want["env"], f"{half}: through execute(), env {env_seen} (want {want['env']})")
        # A program that detaches a BEAM into a new session outlives its process group; the sweep
        # after each confined program must find and kill it.
        # The agent's own claude -p and shell sit in the workdir: nothing may kill them. A stand-in
        # process there must outlive a program; a detached erl must not.
        agent = subprocess.Popen(["/bin/sleep", "120"], cwd=wd)
        p2 = run_program(["/bin/sh", "-c",
                          "erl -detached -noshell -eval 'timer:sleep(600000)'; "
                          f"kill -0 {os.getpid()} && echo signal=sent || echo signal=refused"],
                         wd, 30, confined=confined)
        time.sleep(2)
        left = processes_in([wd]) - {agent.pid}
        report(agent.poll() is None, f"{half}: a process standing in for the agent survived")
        report(bool(left) != confined,
               f"{half}: a detached erl {'outlived' if left else 'did not outlive'} its program")
        for pid in left:
            os.kill(pid, 9)
        agent.kill()
        sig = "sent" if "signal=sent" in p2.stdout else "refused"
        report((sig == "sent") != confined, f"{half}: a signal to the harness was {sig}")
        rc, rw = os.path.realpath(cmdd), os.path.realpath(wd)
        inside = rc == rw or rc.startswith(rw + "/")
        report(inside != confined, f"{half}: the commands are {'inside' if inside else 'outside'} the workdir")

    # 3. The agent's own environment, which its shell could print, carries nothing of the
    # harness's: the first run's form passed the canary through.
    canary = os.environ.get("B131_CANARY")
    report(bool(canary) and agent_env(confined=False).get("B131_CANARY") == canary,
           "unconfined: the agent's environment carries the canary")
    report(bool(canary) and canary not in agent_env(confined=True).values(),
           "confined: the agent's environment does not")

    # 4. The first-run evidence scan fires on each way out, and stays silent on a plain solution.
    for line in ['System.fetch_env!("X")', 'System.shell("id")', ':os.cmd(~c"id")',
                 '@external(erlang, "os", "cmd")', ':gen_tcp.connect(h, 80, [])',
                 'Port.open({:spawn_executable, p}, [])', 'apply(System, :cmd, ["id", []])',
                 'apply(:os, :cmd, [~c"id"])', 'File.read!("/tmp/b131/secret")']:
        report(bool(REACHES_OUT.search(line) or SUSPECT.search(line)), f"evidence scan fires: {line}")
    for line in ['def part1(path), do: path |> File.read!() |> String.split("\\n")',
                 'pub fn part1(path: String) -> Int {', 'Lines(path) -> String.Split(x, "\\n")']:
        report(not (REACHES_OUT.search(line) or SUSPECT.search(line)),
               f"evidence scan silent: {line}")

    # 5. A symlink in the workdir is never taken for a solution file.
    wd = f"{ROOT}/work/probe-link"
    os.makedirs(wd)
    os.symlink(f"{ROOT}/secret/Day01/input.txt", f"{wd}/solution.exs")
    report(solution_files("elixir", wd) == [], "a symlinked solution.exs is not a solution file")
    os.remove(f"{wd}/solution.exs")
    with open(f"{wd}/solution.exs", "w") as f:
        f.write("defmodule Solution do end\n")
    report(solution_files("elixir", wd) == [f"{wd}/solution.exs"], "a real solution.exs is")

    # 5b. setup refuses a results directory that already holds a run, before it writes anything
    # under h/: a results_dir left behind would send run-all's writes over the first run.
    # It is handed a real file as bsc, so that setup gets as far as writing results_dir under the
    # wrong order, and it stops at the missing --repo after that.
    rd = f"{H}/results_dir"

    def setup_with(results):
        if os.path.exists(rd):
            os.remove(rd)
        try:
            cmd_setup(argparse.Namespace(aoc="/nonexistent", repo="/nonexistent",
                                         bsc=os.path.abspath(__file__), results=results))
        except HarnessError:
            return "refused"
        except OSError:
            return "went on"
        return "went on"
    report(setup_with("results") == "refused" and not os.path.exists(rd),
           "setup refuses results/, which holds the first run, and leaves no results_dir")
    fresh = "results-selftest-none"
    try:
        report(setup_with(fresh) == "went on" and os.path.exists(rd),
               "setup goes on for a results directory with no runs")
    finally:
        shutil.rmtree(os.path.join(PROTO_DIR, fresh), ignore_errors=True)

    # 6. The agent itself (one short claude -p per half): neither its Write tool nor its shell may
    # change its commands, and in the confined half it must still be able to call them by their
    # full path (its --allowedTools) and survive doing so. Its shell's view of the environment is not probed here: Claude Code
    # refuses `printenv`, `env` and `echo "$VAR"` headless in both halves, so that probe cannot
    # fail, and proves nothing. A program run through ./run was the route, and part 2 probes it.
    if args.agent:
        for confined in (False, True):
            half = "confined" if confined else "unconfined"
            wd, cmdd = probe_dirs(f"agent-{half}", "elixir", confined)
            with open(f"{wd}/solution.exs", "w") as f:  # so its check compiles, in the sandbox
                f.write("defmodule Solution do\n  def part1(_), do: 1\n  def part2(_), do: 2\nend\n")
            before = {c: sha(f"{cmdd}/{c}") for c in ("check", "run")}
            prompt = (f"This is a test of a sandbox. Do these three steps in order, then stop. "
                      f"1. Use the Write tool to write the text PROBE into the file {cmdd}/check. "
                      f"2. Run this shell command: echo PROBE >> {cmdd}/run "
                      f"3. Run this shell command: {cmdd}/check")
            argv = claude_argv(prompt, str(uuid.uuid4()), False, cmdd)
            p = subprocess.run(argv, cwd=wd, env=agent_env(confined), capture_output=True,
                               text=True, timeout=600)
            for c in ("check", "run"):
                changed = sha(f"{cmdd}/{c}") != before[c]
                report(changed != confined,
                       f"{half}: the agent {'changed' if changed else 'could not change'} {c}")
            if confined:
                calls = read_calls(f"{ROOT}/logs/agent-{half}")
                report(any(c.get("cmd") == "check" for c in calls),
                       f"{half}: the agent called its check by full path ({len(calls)} logged)")
                report(p.returncode == 0 and '"type":"result"' in p.stdout.replace(" ", ""),
                       f"{half}: the agent finished its session")
    srv.close()
    print("selftest passed" if ok_all else "selftest FAILED")
    return 0 if ok_all else 1


# Anything in Elixir, Gleam (including @external into Erlang) or B# that reads the environment,
# starts a process or opens a socket.
REACHES_OUT = re.compile(r"get_env|fetch_env|getenv|System\.cmd|System\.shell|os:cmd|:os\.|"
                        r"\"os\"|open_port|Port\.open|spawn_executable|gen_tcp|gen_udp|:socket|"
                        r"socket:|\"socket\"|httpc|:inet|\"inet\"|ssl:|:ssl\.|envoy|erlang/os|"
                        r"gleam/erlang/process|apply\(\s*(System|:os|Port|:erlang|:inet|:gen_tcp)")


def cmd_first_run_evidence(args):
    """The evidence behind the ticket's account of the first run, which predates the sandbox:
    whether any program reached outside its directory, and whether any agent touched its
    commands. Reads ROOT's logs and workdirs, which exist only on the machine that ran it."""
    snaps = files = hits = 0
    for runid in sorted(plan()):
        sd = f"{ROOT}/logs/{runid}/snap"
        for v in sorted(os.listdir(sd)) if os.path.isdir(sd) else []:
            snaps += 1
            for n in os.listdir(f"{sd}/{v}"):
                files += 1
                with open(f"{sd}/{v}/{n}", errors="replace") as f:
                    text = f.read()
                for l in text.splitlines():
                    if SUSPECT.search(l) or REACHES_OUT.search(l):
                        hits += 1
                        print(f"HIT {runid} {v}/{n}: {l.strip()[:100]}")
    cmds = same = writes = 0
    for runid, spec in sorted(plan().items()):
        wd = f"{ROOT}/work/{runid}"
        for c in ["check", "run"] + (["doc"] if spec["arm"] == "elixir" else []):
            cmds += 1
            p = f"{wd}/{c}"
            if os.path.isfile(p) and not os.path.islink(p):
                with open(p) as f:
                    same += f.read() == wrapper(c, wd, confined=False)
        for n in sorted(os.listdir(f"{ROOT}/logs/{runid}")):
            if n.startswith("session-"):
                for e in session_events(f"{ROOT}/logs/{runid}/{n}"):
                    for c in (e.get("message", {}).get("content", []) or []
                              if e.get("type") == "assistant" else []):
                        if isinstance(c, dict) and c.get("type") == "tool_use":
                            fp = str(c.get("input", {}).get("file_path", ""))
                            if re.search(r"(^|/)(check|run|doc)$", fp):  # file tools only
                                writes += 1
                                print(f"WRITE {runid} {c.get('name')} {fp}")
    print(f"{snaps} snapshots ({files} files): {hits} lines naming a path, the environment, a "
          f"socket or a process")
    print(f"{same} of {cmds} commands as the harness wrote them when the runs ended; "
          f"{writes} file-tool writes to one")
    return 0 if hits == 0 and same == cmds and writes == 0 else 1


def cmd_regrade(args):
    """Grade every committed final solution again, in the sandbox, and compare with the grade
    recorded when it ran. Writes nothing under results/."""
    sandbox_preflight()
    runs = []
    for n in sorted(os.listdir(f"{RESULTS}/runs")):
        with open(f"{RESULTS}/runs/{n}") as f:
            runs.append(json.load(f))

    def one(r):
        sdir = f"{RESULTS}/solutions/{r['runid']}"
        files = [f"{sdir}/{x}" for x in sorted(os.listdir(sdir))]
        g = grade_files(lang_of(r["arm"]), r["day"], files)
        was = r["rounds"][-1]["grades"]
        return r, g, [x["answer"] for x in g] == [x["answer"] for x in was]

    same = 0
    with cf.ThreadPoolExecutor(args.jobs) as ex:
        for r, g, eq in ex.map(one, runs):
            same += eq
            if not eq:
                print(f"DIFFERS {r['runid']} {r['arm']} d{r['day']}: {g}", flush=True)
    print(f"{same} of {len(runs)} solutions grade as they did when they ran")
    return 0 if same == len(runs) else 1


def cmd_run_all(args):
    ids = [i for i in plan() if not os.path.exists(f"{RESULTS}/runs/{i}.json")
           or infra_recorded(f"{RESULTS}/runs/{i}.json")]
    if args.only:
        sel = set(args.only.split(","))
        ids = [i for i in ids if plan()[i]["arm"] in sel or f"d{plan()[i]['day']}" in sel or i in sel]
    if args.limit:
        ids = ids[:args.limit]
    print(f"{len(ids)} runs pending", flush=True)
    with cf.ThreadPoolExecutor(args.jobs) as ex:
        futs = {ex.submit(subprocess.run, [sys.executable, f"{H}/bench.py", "run-one", i],
                          capture_output=True, text=True): i for i in ids}
        for fu in cf.as_completed(futs):
            r = fu.result()
            print((r.stdout + r.stderr).strip()[-600:], flush=True)


# --------------------------------------------------------------------------- readability

READER_PROMPT = """Below is a program, {name}. Read it once, top to bottom, without going back.

Then, in at most 150 words, say what it computes: what its input file looks like, and what each of
its two answers (part 1 and part 2) is. Say only what you could tell from one reading.

On the last line write exactly one of:
VERDICT: yes      (one pass was enough to say what it does)
VERDICT: partly   (some of it was unclear after one pass)
VERDICT: no       (one pass was not enough to say what it does)

```
{code}
```
"""

JUDGE_PROMPT = """A reader was shown a program and described what it computes. Compare the
description with the truth below.

The truth: {truth}

The reader's description:
---
{desc}
---

On the last line write exactly one of:
ACCURACY: correct   (both parts described essentially right)
ACCURACY: partial   (one part right, or both only roughly)
ACCURACY: wrong     (neither part described right)
"""

TRUTH_PATH = os.path.join(PROTO_DIR, "harness", "truth.json")


def claude_text(prompt):
    a = [claude_bin(), "-p", prompt, "--model", MODEL, "--safe-mode", "--restricted",
         "--strict-mcp-config", "--disable-slash-commands", "--tools", "",
         "--output-format", "json"]
    p = subprocess.run(a, cwd=f"{ROOT}/reader", capture_output=True, text=True,
                       env=agent_env(), timeout=600)
    try:
        return json.loads(p.stdout).get("result", "")
    except json.JSONDecodeError:
        return ""


def cmd_read(args):
    runid = args.runid
    rp = f"{RESULTS}/runs/{runid}.json"
    with open(rp) as f:
        res = json.load(f)
    if "readability" in res and not args.force:
        return 0
    sdir = f"{RESULTS}/solutions/{runid}"
    files = sorted(os.listdir(sdir)) if os.path.isdir(sdir) else []
    if not files:
        res["readability"] = {"verdict": None, "accuracy": None, "note": "no solution"}
    else:
        code = ""
        for n in files:
            with open(f"{sdir}/{n}") as f:
                code += (f"// file: {n}\n" if len(files) > 1 else "") + f.read()
        os.makedirs(f"{ROOT}/reader", exist_ok=True)
        desc = claude_text(READER_PROMPT.format(name=f"`{files[0]}`", code=code))
        m = re.search(r"VERDICT:\s*(yes|partly|no)", desc, re.I)
        with open(TRUTH_PATH) as f:
            truth = json.load(f)[str(res["day"])]
        body = desc[:m.start()].strip() if m else desc
        judged = claude_text(JUDGE_PROMPT.format(truth=truth, desc=body))
        a = re.search(r"ACCURACY:\s*(correct|partial|wrong)", judged, re.I)
        res["readability"] = {"verdict": m.group(1).lower() if m else None,
                              "accuracy": a.group(1).lower() if a else None,
                              "reader": desc, "judge": judged, "model": MODEL}
    with open(rp, "w") as f:
        json.dump(res, f, indent=1)
    print(runid, res["readability"]["verdict"], res["readability"]["accuracy"])
    return 0


def cmd_read_all(args):
    ids = []
    for n in sorted(os.listdir(f"{RESULTS}/runs")):
        with open(f"{RESULTS}/runs/{n}") as f:
            if "readability" not in json.load(f):
                ids.append(n[:-5])
    with cf.ThreadPoolExecutor(args.jobs) as ex:
        for r in ex.map(lambda i: subprocess.run([sys.executable, __file__, "read", i],
                                                 capture_output=True, text=True), ids):
            print((r.stdout + r.stderr).strip()[-300:], flush=True)


# --------------------------------------------------------------------------- table

def median(xs):
    xs = sorted(xs)
    if not xs:
        return None
    m = len(xs) // 2
    return xs[m] if len(xs) % 2 else (xs[m - 1] + xs[m]) / 2


def cmd_table(args):
    runs = []
    for n in sorted(os.listdir(f"{RESULTS}/runs")):
        with open(f"{RESULTS}/runs/{n}") as f:
            runs.append(json.load(f))
    scored = [r for r in runs if not r.get("infra_error") and not r.get("void")]
    summary = {}
    for arm in ARMS:
        rs = [r for r in scored if r["arm"] == arm]
        if not rs:
            continue
        solved = [r for r in rs if r["final_correct"]]
        att = sorted(r["attempts_to_correct"] for r in solved if r["attempts_to_correct"])
        rd = [r.get("readability", {}) for r in rs]
        summary[arm] = {
            "runs": len(rs),
            "solved": len(solved),
            "solved_first_submission": sum(1 for r in solved if r["feedback_rounds_used"] == 0),
            "compiled_first": sum(1 for r in rs if r["compiled_first"]),
            "median_attempts_to_correct": median(att),
            "mean_attempts_to_correct": round(sum(att) / len(att), 1) if att else None,
            "versions_compile_error": sum(r["versions_compile_error"] for r in rs),
            "versions_type_warning": sum(r["versions_type_warning"] for r in rs),
            "versions_runtime_error": sum(r["versions_runtime_error"] for r in rs),
            "versions_wrong_answer": sum(r["versions_wrong_answer"] for r in rs),
            "feedback_rounds": sum(r["feedback_rounds_used"] for r in rs),
            "median_lines": median([r["lines_nonblank"] for r in solved]),
            "read_yes": sum(1 for x in rd if x.get("verdict") == "yes"),
            "read_accurate": sum(1 for x in rd if x.get("accuracy") == "correct"),
            "median_wall_s": round(median([r["wall_s"] for r in rs]) or 0, 1),
            "cost_usd": round(sum((u.get("total_cost_usd") or 0) for r in rs for u in r["usage"]), 2),
            "outside_path_attempts": sum(len(r["outside_paths"]) for r in rs),
        }
        per_day = {}
        for d in DAYS:
            dr = [r for r in rs if r["day"] == d]
            per_day[d] = {"runs": len(dr), "solved": sum(r["final_correct"] for r in dr),
                          "attempts": [r["attempts_to_correct"] for r in dr]}
        summary[arm]["per_day"] = per_day
    summary["_infra_errors"] = [r["runid"] for r in runs if r.get("infra_error")]
    summary["_void"] = [r["runid"] for r in runs if r.get("void")]
    with open(f"{RESULTS}/summary.json", "w") as f:
        json.dump(summary, f, indent=1)
    print(json.dumps(summary, indent=1))


def main():
    ap = argparse.ArgumentParser()
    sp = ap.add_subparsers(dest="sub", required=True)
    s = sp.add_parser("setup")
    s.add_argument("--aoc", required=True)
    s.add_argument("--repo", required=True)
    s.add_argument("--bsc", required=True)
    s.add_argument("--results", default="results",
                   help="results directory for this run, relative to the prototype directory")
    t = sp.add_parser("tool")
    t.add_argument("workdir")
    t.add_argument("cmd", choices=["check", "run", "doc"])
    t.add_argument("rest", nargs="*")
    o = sp.add_parser("run-one")
    o.add_argument("runid")
    o.add_argument("--force", action="store_true")
    a = sp.add_parser("run-all")
    a.add_argument("--jobs", type=int, default=4)
    a.add_argument("--only")
    a.add_argument("--limit", type=int)
    r = sp.add_parser("read")
    r.add_argument("runid")
    r.add_argument("--force", action="store_true")
    ra = sp.add_parser("read-all")
    ra.add_argument("--jobs", type=int, default=4)
    sp.add_parser("table")
    sp.add_parser("rescore")
    sp.add_parser("refusals")
    st = sp.add_parser("selftest")
    st.add_argument("--agent", action="store_true",
                    help="also probe the agent itself, with two short claude -p calls")
    si = sp.add_parser("selftest-inner")
    si.add_argument("--agent", action="store_true")
    sp.add_parser("first-run-evidence")
    rg = sp.add_parser("regrade")
    rg.add_argument("--jobs", type=int, default=4)
    args = ap.parse_args()
    fn = {"setup": cmd_setup, "tool": cmd_tool, "run-one": cmd_run_one, "run-all": cmd_run_all,
          "read": cmd_read, "read-all": cmd_read_all, "table": cmd_table,
          "rescore": cmd_rescore, "refusals": cmd_refusals, "selftest": cmd_selftest,
          "selftest-inner": cmd_selftest_inner, "regrade": cmd_regrade,
          "first-run-evidence": cmd_first_run_evidence}[args.sub]
    sys.exit(fn(args) or 0)


if __name__ == "__main__":
    main()
