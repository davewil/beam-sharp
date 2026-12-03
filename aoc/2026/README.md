# Advent of Code 2026 in B#

**The 2026 puzzles, used to find out what B# is missing and which of its planned features matter
most.** David says how he wants a puzzle solved; the B# is written to that; whatever had to leave
the language to get there is recorded below. Started 2026-12-02.

The two puzzles in [`../README.md`](../README.md) asked whether B# could solve AoC at all. This
directory asks a narrower question of every puzzle: **what did this one need that the language did
not have?**

## A day, in order

The same order David's Go solutions follow, with `go test` and `go run` replaced by one script.

**Fill gaps when required, not by default** (David, 2026-12-02). When a puzzle can be written with
what B# has, it is written that way, and a second shape that would want something new is logged in
Linear and not built. A gap goes in the table below only when a solution could not avoid it.

0. `git fetch`, and if `master` is behind `origin/master`, rebase and rebuild the compiler. A gap
   measured on an old compiler is not a gap: Day 1's first tally was taken 71 commits behind, and
   reported a dictionary gap that F75 had closed six weeks earlier.
1. `aoc/bin/fetch.sh 2026 N` writes `puzzle.md` and `input.txt` into `DayNN/`.
2. Copy the worked example out of `puzzle.md` into `DayNN/example.txt`.
3. Write `TestPartOne` in `dayNN_test.bs` with the answer the puzzle text gives for the example.
   `aoc/bin/day.sh 2026 N` shows it fail.
4. Solve part one in `dayNN.bs` until the test passes, then read the answer for the real input
   off the same run.
5. Once the site accepts it, `aoc/bin/fetch.sh --refresh 2026 N` adds part two to `puzzle.md`,
   and the accepted answer with it. Repeat 3 and 4 for `TestPartTwo`. When part two brings a
   worked example of its own, that goes in `DayNN/example2.txt`, and `day.sh` hands it to any
   test whose name ends `Two`.

`fetch.sh` needs your session saved once: run `aoc/bin/session-wizard.sh`, and again whenever
`aoc/bin/fetch.sh --check 2026 N` says the site no longer accepts it.

| File in `DayNN/` | What it is | In git |
|---|---|---|
| `index.bs` | the `using` lines the day's files share | yes |
| `dayNN.bs` | `PartOne` and `PartTwo`, each taking the path of an input | yes |
| `dayNN_test.bs` | `TestPartOne` and `TestPartTwo`, each taking the path of the example | yes |
| `puzzle.md`, `input.txt`, `example.txt`, `example2.txt` | the puzzle text, your input, the worked example, and part two's when it has its own | no |

## Results

A puzzle is **solved** only when the site accepted the answer. `puzzle.md` carries the site's own
"Your puzzle answer was" line once it has, so that check is not one written here.

| Puzzle | Result |
|---|---|
| Day 1 | **solved**, both parts: the site accepted 689672100 and 157068288 |
| Day 2 | **solved**, both parts: the site accepted 3895 and 6337 |

## What each puzzle needed that B# does not have

One row per gap. **A puzzle is added to a row only when its solution really carries the
workaround** — a `using` line, a helper standing in for a missing operation, or work done in the
shell before `bsc` sees anything. The count of puzzles is the evidence; the order features get
built in is Linear's, and is not kept here.

| Gap | Puzzles that hit it | Workaround in the solution | Where it stands |
|---|---|---|---|
| sort by something other than the value itself | Day 1, Day 2 | Day 1: each `(id, count)` swapped to `(count, id)`, then `List.Sort` and `List.Reverse`. Day 2: each colour turned into its sort key, sorted, and turned back | decided, unbuilt — `SortBy`, [ticket 96](../../wayfinder/issues/96-standard-environment-breadth.md); it is in `Enum`'s roster, [ENG-453](https://linear.app/davewil/issue/ENG-453) |
| a line of text to an `int` | Day 1, through `Input` | `:erlang.binary_to_integer` | decided, unbuilt — `Int.FromString`, [ticket 97](../../wayfinder/issues/97-conversions.md), [ENG-462](https://linear.app/davewil/issue/ENG-462) |
| split text at a separator | Day 1 and Day 2, through `Input` | `:binary.split/3`, then `ValidateAs<list<binary>>` | decided, unbuilt — `String.Split`, ticket 96, [ENG-455](https://linear.app/davewil/issue/ENG-455) |
| read a file | Day 1 and Day 2, through `Input` | `using :file` | asked and not yet decided — [ticket 120](../../wayfinder/issues/120-reading-a-file.md) |
| run the tests and fail when one does | Day 1, Day 2 | `aoc/bin/day.sh` | not a gap in the language. [Ticket 24](../../wayfinder/issues/24-testing-story.md) says any BEAM runner runs a B# test, and measured, EUnit finds and runs one that takes no arguments and is named `Sum_test` ([ticket 121](../../wayfinder/issues/121-who-finds-a-modules-tests.md), withdrawn). The tests here take a path and return a verdict, so they are not that shape. That is this tooling's to change |

Checked on 2026-12-02 at `1cca8c3`. The three operations were each compiled and refused:
`Enum.SortBy` and `List.SortBy`, `Int.FromString`, `String.Split`. Reading a file had no ticket
until 120 was raised from this table. Running tests had ticket 24. 121 was raised with that missed, asked two questions that each
rested on a false claim, and is withdrawn.

**A dictionary is not in this table.** Day 1's tally is `Map.Update(tally, id, 1, n => n + 1)`
over a `map<int, int>`, read back with `Map.ToList`, and both are built
([F75](../../compiler/features/F75-list-and-map-rows.md)). Reading one key, `Map.Get`, is decided
([ENG-324](https://linear.app/davewil/issue/ENG-324)) and was refused by the compiler at `1cca8c3`.
No puzzle has needed it.

Day 1's part two added no row: it is the same ranking read from the other end, and cost one line.

**What the puzzles did not need to leave the language for**, since a tally of gaps says nothing
about this.

- **Day 1**: the fold over the IDs, the tally itself, the lambda that swaps a pair, the pipeline
  that reads top to bottom, taking the first three of a list with one clause head,
  `[(_, a), (_, b), (_, c), .._]`, and `raise` for a list too short to have three.
- **Day 2**: everything apart from reading the input and naming a sort key. A program is read
  into a list of colours by clause heads on the binary, `(<<"r", rest>>) -> [0, ..Colours(rest)]`,
  written as a clause block
  ([ticket 110](../../wayfinder/issues/110-an-optional-clause-block.md)), with the last clause
  raising on a letter that is not a colour. Both parts are one walk over that list, and part two
  is the same walk after a sort. Writing part one's distance as zipped pairs also compiles today
  and is parked in [ENG-1116](https://linear.app/davewil/issue/ENG-1116).

## Before any puzzle: what the tooling needed

Measured 2026-12-02. Three programs had to exist before Day 1 could start, and each one left the
language to do its job. Where a day's solution goes through one of them, as every day does through
`Input` and `day.sh`, that is in the table above. The rest is here.

**Reading an input: [`Input/input.bs`](Input/input.bs).** In August the finding was that *B# can
express the computation and cannot read the question*. That is no longer true, and it is not yet
free. Checked against inputs already in the repository: `Ints` over the 2019 Day 1 input sums to
10077676, which is what `awk` gives, and `Lines` over the 2025 Day 1 input returns 4,732 lines,
which is what `wc -l` gives. A path that cannot be read crashes with
`case_clause (:error, :enoent)` and exit 1.

| Step | What `Input` does today | Where it stands |
|---|---|---|
| read the file | `using :file { (:ok, binary) read_file(binary path) }` | asked, not yet decided — [ticket 120](../../wayfinder/issues/120-reading-a-file.md) |
| split into lines | `:binary.split/3`, returned as `list<term>`, then `ValidateAs<list<binary>>` | decided, unbuilt — `String.Split`, [ticket 96](../../wayfinder/issues/96-standard-environment-breadth.md), [ENG-455](https://linear.app/davewil/issue/ENG-455) |
| a line to an `int` | `using :erlang { int binary_to_integer(binary b) }` | decided, unbuilt — `Int.FromString`, [ticket 97](../../wayfinder/issues/97-conversions.md), [ENG-462](https://linear.app/davewil/issue/ENG-462) |

The `String` rows take and return `string` ([ENG-455](https://linear.app/davewil/issue/ENG-455)),
and a file arrives as `binary`. `ValidateAs<string>` on a `binary` compiles and runs today, so
`Input` gains that step when the rows land, and is not simply two `using` lines shorter.

**Turning a puzzle page into text: [`../tools/PuzzleText/puzzle_text.bs`](../tools/PuzzleText/puzzle_text.bs).**
It cuts the page
at every `<` and walks the pieces through five states, and which step a piece takes is decided by
clause heads on the tag's own spelling: `Step(:part, "/p", _, out)`,
`Step(:part, <<"h2", _>>, text, out)`. That part is the language doing what it was designed for.
Everything that touches the text itself is OTP's:

| Step | What `PuzzleText` does today | Where it stands |
|---|---|---|
| cut the page at `<`, and a piece at its first `>` | `:binary.split/2` and `/3`, each through `ValidateAs<list<binary>>` and an error arm that cannot be reached | `String.Split`, as above |
| decode `&lt;` and the other four entities | `:binary.replace/4`, five times in a pipeline | decided, unbuilt — `String.Replace`, ticket 96, ENG-455 |
| read the page, write the text | `:file.read_file/1`, `:file.write_file/2` | ticket 120 asks about reading; writing follows only from a yes |

One thing it tripped on: a foreign parameter cannot be called `with`, because `with` is a keyword.
The compiler said *syntax error before: with*, which is accurate and does not say why.

**Running a test: [`../bin/day.sh`](../bin/day.sh) and [`Check/check.bs`](Check/check.bs).**
[Ticket 24](../../wayfinder/issues/24-testing-story.md) says a test is ordinary B#, that its crash
is the assertion, and that any BEAM runner runs it. Measured, that holds: EUnit finds and runs a
B# test that takes no arguments and is named for it, `Sum_test`. The transcripts are in
[ticket 121](../../wayfinder/issues/121-who-finds-a-modules-tests.md), which is withdrawn.

The tests here are not that shape. `TestPartOne` takes the path of the worked example and returns
`:pass | (:fail, int, int) | (:count, int, int)`, so EUnit does not find it and could not call it.
`day.sh` does the job: it lists the module's functions with `bsc --api`, runs each one named
`Test...`, and turns anything other than `:pass` into exit 1. It has to read the output, because
`bsc` exits 0 on `(:fail, 6, 7)`: to the compiler that is a function that returned a tuple. A part
that crashes is exit 1 too. Making these tests the shape ticket 24 describes is this tooling's to
do, and is not done: [ENG-1122](https://linear.app/davewil/issue/ENG-1122).

**One error message sends you the wrong way.** `Int.FromString(s)` is refused with *Int is called
but never imported: add `using Int`*, and `String.Split(s, "\n")` with the same words about
`String`. Tickets 96 and 97 decided both names, but neither qualifier is reserved until its rows
are built, so the compiler takes each for a module of yours. `Map.Get`, under a qualifier that is
reserved, gets the accurate message: *`Map` has no operation of that name*.

## The 2026 inputs and puzzle text are not in this repository

Advent of Code asks that a posted repository include neither the puzzle text nor your inputs, and
this one is public. `puzzle.md`, `input.txt` and `example*.txt` under any `aoc/YEAR/DayNN/` are
ignored. A solution's comments say what the code does and do not quote the puzzle. A test carries
the answers the puzzle gives for its worked example, and nothing else of the example (David,
2026-12-03: keep them). The session cookie `fetch.sh` uses is kept in `~/.config/adventofcode/`,
outside the repository.

The 2019 and 2025 inputs under `aoc/` were committed before that rule was written, and an ignore
rule does not untrack them. They stay (David, 2026-12-02).

## Nothing gates this directory

As with the rest of `aoc/`. The inputs and examples are not committed, so CI could not run a day's
tests if a gate existed.

The tooling has tests of its own, [`../bin/test-tooling.sh`](../bin/test-tooling.sh): `day.sh`,
`fetch.sh`, `Check`, `Input` and `PuzzleText`, each driven from its command line with made-up days
and a made-up page, and with a `curl` that makes no request. `bin/verify.sh` does not run it. Run
it after changing any of the five.
