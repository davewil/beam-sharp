#!/usr/bin/env python3
"""Ticket 131 harness: agents writing AoC 2026 Days 1-6 in Elixir, Gleam and B#.

Everything the agents touch lives under ROOT (/tmp/b131), outside the repository, so that
no path an agent can see names the project. `setup` copies this file and `bsc` there; the
agents' `./run`, `./check` and `./doc` commands are thin wrappers that call
`ROOT/h/bench.py tool ...`, which logs every call with a snapshot of the solution.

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
  selftest                show the Elixir type-warning count firing, and silent on the fix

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

ROOT = "/tmp/b131"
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

HARNESS_DIR = os.path.dirname(os.path.abspath(__file__))
if os.path.realpath(HARNESS_DIR) == os.path.realpath(H):  # the copy `setup` made: the repo's prototype directory is recorded there
    with open(f"{H}/proto_dir") as _f:
        PROTO_DIR = _f.read().strip()
else:
    PROTO_DIR = os.path.dirname(HARNESS_DIR)
RESULTS = os.path.join(PROTO_DIR, "results")


def lang_of(arm):
    return "bs" if arm.startswith("bs") else arm


def env():
    e = dict(os.environ)
    e["PATH"] = TOOL_PATH
    e["LC_ALL"] = "en_US.UTF-8"
    e["LANG"] = "en_US.UTF-8"
    return e


# --------------------------------------------------------------------------- setup

def strip_answers(text):
    out = [l for l in text.splitlines() if not l.startswith("Your puzzle answer was")]
    return "\n".join(out).rstrip() + "\n"


def cmd_setup(args):
    aoc = args.aoc
    repo = args.repo
    os.makedirs(H, exist_ok=True)
    shutil.copy(os.path.abspath(__file__), f"{H}/bench.py")
    with open(f"{H}/proto_dir", "w") as f:
        f.write(PROTO_DIR)
    shutil.copy(args.bsc, f"{H}/bsc")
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


def gleam_template():
    tpl = f"{ROOT}/gleam_tpl"
    if os.path.exists(f"{tpl}/manifest.toml"):
        return
    if os.path.exists(tpl):
        shutil.rmtree(tpl)
    subprocess.run(["gleam", "new", "--name", "solution", "--skip-git", "--skip-github", tpl],
                   env=env(), check=True, capture_output=True)
    subprocess.run(["gleam", "add", "simplifile@2.7.0"], cwd=tpl, env=env(), check=True,
                   capture_output=True)
    shutil.rmtree(f"{tpl}/test")
    os.remove(f"{tpl}/README.md")
    with open(f"{tpl}/src/solution.gleam", "w") as f:
        f.write("pub fn main() { Nil }\n")
    subprocess.run(["gleam", "build"], cwd=tpl, env=env(), check=True, capture_output=True)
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


def task_text(arm, day):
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

def wrapper(name, workdir):
    return f'#!/bin/sh\nexec /usr/bin/python3 {H}/bench.py tool "{workdir}" {name} "$@"\n'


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
    cmds = ["check", "run"] + (["doc"] if lang == "elixir" else [])
    for c in cmds:
        p = f"{wd}/{c}"
        with open(p, "w") as f:
            f.write(wrapper(c, wd))
        os.chmod(p, 0o755)
    with open(f"{wd}/TASK.md", "w") as f:
        f.write(task_text(arm, day))
    logd = f"{ROOT}/logs/{runid}"
    if os.path.exists(logd):
        shutil.rmtree(logd)
    os.makedirs(logd)
    with open(f"{logd}/cfg.json", "w") as f:
        json.dump({"runid": runid, "arm": arm, "day": day, "lang": lang, "workdir": wd}, f)
    return wd, logd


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
    return [p for p in cands if os.path.isfile(p) and not p.endswith((".beam", ".abstr"))]


TYPE_WARNING = re.compile(r"(type warning|typing violation) found at")


def build(lang, wd):
    """Compile. Returns (ok, output, type_warnings)."""
    if lang == "elixir":
        if not os.path.exists(f"{wd}/solution.exs"):
            return False, "solution.exs does not exist", 0
        p = subprocess.run(["elixir", "-e", 'Code.compile_file("solution.exs")'], cwd=wd,
                           env=env(), capture_output=True, text=True, timeout=RUN_TIMEOUT_S)
    elif lang == "gleam":
        p = subprocess.run(["gleam", "build"], cwd=wd, env=env(), capture_output=True,
                           text=True, timeout=RUN_TIMEOUT_S)
    else:
        out = f"{ROOT}/tmp/bsc-{os.getpid()}"
        os.makedirs(out, exist_ok=True)
        p = subprocess.run([f"{H}/bsc", "-o", out, "Solution"], cwd=wd, env=env(),
                           capture_output=True, text=True, timeout=RUN_TIMEOUT_S)
        shutil.rmtree(out, ignore_errors=True)
    text = p.stdout + p.stderr
    return p.returncode == 0, text, len(TYPE_WARNING.findall(text))


def erl_bin_literal(s):
    return '<<"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"/utf8>>'


def execute(lang, wd, part, paths, timeout):
    """Run one part on files already resolved to absolute paths. Returns (status, output, answer)."""
    if lang == "elixir":
        code = ('Code.require_file("solution.exs"); '
                'args = String.split(System.fetch_env!("B131_ARGS"), "\\n"); '
                f'IO.inspect(apply(Solution, :part{part}, args), limit: :infinity, '
                'printable_limit: :infinity)')
        argv = ["elixir", "-e", code]
    elif lang == "gleam":
        ok, text, _ = build(lang, wd)
        if not ok:
            return "compile_error", text, None
        args = ", ".join(erl_bin_literal(p) for p in paths)
        ebin = [x for d in sorted(os.listdir(f"{wd}/build/dev/erlang"))
                for x in ("-pa", f"{wd}/build/dev/erlang/{d}/ebin")]
        argv = (["erl", "-noshell"] + ebin +
                ["-eval", f'io:format("~p~n", [solution:part{part}({args})]), halt(0).'])
    else:
        out = f"{ROOT}/tmp/bsr-{os.getpid()}-{time.time_ns()}"
        os.makedirs(out, exist_ok=True)
        fn = "PartOne" if part == 1 else "PartTwo"
        argv = [f"{H}/bsc", "-o", out, "Solution", fn] + ['"' + p + '"' for p in paths]
    e = env()
    e["B131_ARGS"] = "\n".join(paths)
    try:
        p = subprocess.run(argv, cwd=wd, env=e, capture_output=True, text=True,
                           timeout=timeout)
    except subprocess.TimeoutExpired:
        return "timeout", f"timed out after {timeout}s", None
    finally:
        if lang == "bs":
            shutil.rmtree(out, ignore_errors=True)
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
    wd = os.path.realpath(args.workdir)
    with open(f"{ROOT}/logs/{os.path.basename(wd)}/cfg.json") as f:
        cfg = json.load(f)
    lang = cfg["lang"]
    logd = f"{ROOT}/logs/{cfg['runid']}"
    log = f"{logd}/calls.jsonl"
    rest = args.rest
    if args.cmd == "doc":
        name = rest[0] if rest else ""
        if not re.fullmatch(r"[A-Z][A-Za-z0-9_.]*(\.[a-z_][A-Za-z0-9_?!]*)?(/\d+)?", name):
            print("usage: ./doc Module or ./doc Module.function/arity")
            return 2
        p = subprocess.run(["elixir", "-e", f"require IEx.Helpers; IEx.Helpers.h({name})"],
                           cwd=wd, env=env(), capture_output=True, text=True, timeout=60)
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
        shutil.copy(p, snap)
    entry = {"i": n, "t": time.time(), "cmd": args.cmd, "args": rest}
    if args.cmd == "check":
        ok, text, tw = build(lang, wd)
        entry.update(phase="ok" if ok else "compile_error", type_warnings=tw)
        out, code = text, 0 if ok else 1
    else:
        if len(rest) < 2 or rest[0] not in ("1", "2"):
            print("usage: ./run 1 FILE   or   ./run 2 FILE")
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
            ok, text, tw = build(lang, wd)
            entry["type_warnings"] = tw
            if not ok:
                entry.update(phase="compile_error")
                out, code = text, 1
            else:
                status, rtext, ans = execute(lang, wd, part, paths, RUN_TIMEOUT_S)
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
    gd = f"{ROOT}/grade/{h.hexdigest()[:16]}-{lang}-{day}"
    if os.path.exists(gd):
        shutil.rmtree(gd)
    if lang == "gleam":
        shutil.copytree(f"{ROOT}/gleam_tpl", gd)
        for p in files:
            shutil.copy(p, f"{gd}/src/")
    elif lang == "bs":
        os.makedirs(f"{gd}/Solution")
        for p in files:
            shutil.copy(p, f"{gd}/Solution/")
    else:
        os.makedirs(gd)
        for p in files:
            shutil.copy(p, gd)
    sec = f"{ROOT}/secret/Day{day:02d}"
    res = []
    for part in (1, 2):
        paths = [f"{sec}/input.txt"] + ([f"{sec}/pins.txt"] if day == 6 and part == 2 else [])
        if lang != "gleam":
            ok, text, _ = build(lang, gd)
            if not ok:
                res.append({"status": "compile_error", "answer": None, "correct": False})
                continue
        status, _, ans = execute(lang, gd, part, paths, GRADE_TIMEOUT_S)
        res.append({"status": status, "answer": ans,
                    "correct": status == "ok" and ans == ANSWERS[day][part - 1]})
    shutil.rmtree(gd, ignore_errors=True)
    GRADE_CACHE[key] = res
    return res


# --------------------------------------------------------------------------- one run

def claude_argv(prompt, session, resume):
    a = ["claude", "-p", prompt, "--model", MODEL, "--safe-mode", "--restricted",
         "--strict-mcp-config", "--disable-slash-commands",
         "--tools", "Read,Write,Edit,Glob,Grep,Bash",
         "--allowedTools", "Bash(./run:*)", "Bash(./check:*)", "Bash(./doc:*)",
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


def audit(events, wd):
    """Tool calls that named a path outside the workdir, and whether they succeeded."""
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
    wd, logd = prepare(runid, spec)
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
            p = subprocess.Popen(claude_argv(prompt, session, rnd > 0), cwd=wd, stdout=tf,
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
        shutil.copy(p, f"{RESULTS}/solutions/{runid}/")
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


def agent_env():
    e = dict(os.environ)
    e["LC_ALL"] = "en_US.UTF-8"
    for k in list(e):
        if k.startswith("CLAUDE_CODE_") or k in ("CLAUDECODE",):
            e.pop(k)
    return e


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
    """Lines in a solution that could reach a file it was not handed. A solution runs outside
    the agent's sandbox, so one naming a path is voided rather than trusted."""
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
    outside = audit(events, wd)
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
    """The Elixir type-warning count must fire on a type fault and stay silent on its fix."""
    wd = f"{ROOT}/selftest"
    os.makedirs(wd, exist_ok=True)
    cases = [("def bad(x) when is_integer(x), do: String.upcase(x)", 1),
             ("def good(x) when is_binary(x), do: String.upcase(x)", 0)]
    ok_all = True
    for body, want in cases:
        with open(f"{wd}/solution.exs", "w") as f:
            f.write(f"defmodule Solution do\n  {body}\nend\n")
        ok, _, tw = build("elixir", wd)
        good = ok and (tw >= 1) == (want >= 1)
        ok_all &= good
        print(f"{'ok ' if good else 'FAIL'} type warnings={tw} expected {'some' if want else 'none'}: {body}")
    return 0 if ok_all else 1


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
    a = ["claude", "-p", prompt, "--model", MODEL, "--safe-mode", "--restricted",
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
            "median_wall_s": round(median([r["wall_s"] for r in rs]), 1),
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
    sp.add_parser("selftest")
    args = ap.parse_args()
    fn = {"setup": cmd_setup, "tool": cmd_tool, "run-one": cmd_run_one, "run-all": cmd_run_all,
          "read": cmd_read, "read-all": cmd_read_all, "table": cmd_table,
          "rescore": cmd_rescore, "refusals": cmd_refusals, "selftest": cmd_selftest}[args.sub]
    sys.exit(fn(args) or 0)


if __name__ == "__main__":
    main()
