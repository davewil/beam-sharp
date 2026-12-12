# Advent of Code 2026 in B#

**The 2026 puzzles, used to find out what B# is missing and which of its planned features matter
most.** David says how he wants a puzzle solved; the B# is written to that; whatever had to leave
the language to get there is recorded below. Started 2026-12-02.

The two puzzles in [`../README.md`](../README.md) asked whether B# could solve AoC at all. This
directory asks a narrower question of every puzzle: **what did this one need that the language did
not have?**

[CHEATSHEET.md](CHEATSHEET.md) lists what `bsc` refuses that a C#, Elixir or Rust writer will try,
and the form it accepts instead.

## A day, in order

The same order David's Go solutions follow, with `go test` and `go run` replaced by one script.

**Fill gaps when required, not by default** (David, 2026-12-02). When a puzzle can be written with
what B# has, it is written that way, and a second shape that would want something new is logged in
Linear and not built. A gap goes in the table below only when a solution could not avoid it.

0. `git fetch`, and if `master` is behind `origin/master`, rebase and rebuild the compiler. A gap
   measured on an old compiler is not a gap: Day 1's first tally was taken 71 commits behind, and
   reported a dictionary gap that F75 had closed six weeks earlier.
1. `aoc/bin/fetch.sh 2026 N` writes `puzzle.md` and `input.txt` into `DayNN/`.
2. Copy the worked example out of `puzzle.md` into `DayNN/example.txt`. When the puzzle gives
   several, they all go in that file in the puzzle's order: one to a line where each is a line,
   and with a blank line between where each is several, which `Input.Groups` reads.
3. Write `PartOne_test` in `dayNN_test.bs` with the answer the puzzle text gives for the example.
   `aoc/bin/day.sh 2026 N` shows it fail.
4. Solve part one in `dayNN.bs` until the test passes, then read the answer for the real input
   off the same run.
5. Once the site accepts it, `aoc/bin/fetch.sh --refresh 2026 N` adds part two to `puzzle.md`,
   and the accepted answer with it. Repeat 3 and 4 for `PartTwo_test`. When part two brings a
   worked example of its own, that goes in `DayNN/example2.txt`, and the test names that file.

`fetch.sh` needs your session saved once: run `aoc/bin/session-wizard.sh`, and again whenever
`aoc/bin/fetch.sh --check 2026 N` says the site no longer accepts it.

| File in `DayNN/` | What it is | In git |
|---|---|---|
| `index.bs` | the `using` lines the day's files share | yes |
| `dayNN.bs` | `PartOne` and `PartTwo`, each taking the path of an input | yes |
| `dayNN_test.bs` | `PartOne_test` and `PartTwo_test`, each taking no arguments and naming the example it reads | yes |
| `puzzle.md`, `input.txt`, `example.txt`, `example2.txt` | the puzzle text, your input, the worked example, and part two's when it has its own | no |
| `pins.txt` | Day 6 only: the numbers part two's text gives to go with your input, copied out by hand | no |

## Results

A puzzle is **solved** only when the site accepted the answer. `puzzle.md` carries the site's own
"Your puzzle answer was" line once it has, so that check is not one written here.

| Puzzle | Result |
|---|---|
| Day 1 | **solved**, both parts: the site accepted 689672100 and 157068288 |
| Day 2 | **solved**, both parts: the site accepted 3895 and 6337 |
| Day 3 | **solved**, both parts: the site accepted 300 and 1219 |
| Day 4 | **solved**, both parts: the site accepted 7928 and 1844 |
| Day 5 | **solved**, both parts: the site accepted 14771 and 43203833 |
| Day 6 | **solved**, both parts: the site accepted 943 and `43,58` |
| Day 7 | **solved**, both parts: the site accepted `17123,16607` and `15118,10591` |
| Day 8 | **solved**, both parts: the site accepted `hnnrsmtrnbhrpsmh` and `shmtrnbpprhmtbps` |
| Day 9 | **solved**, both parts: the site accepted 8049128194 and 8696750819 |
| Day 10 | **solved**, both parts: the site accepted 34749388800 and 616917600 |
| Day 11 | **solved**, both parts: the site accepted 3475220307 and 144448761156520 |
| Day 12 | **solved**: the site accepted 886941768387302 for part one. Part two asks for no answer and needed no code |

## What each puzzle needed that B# does not have

One row per gap. **A puzzle is added to a row only when its solution really carries the
workaround** — a `using` line, a helper standing in for a missing operation, or work done in the
shell before `bsc` sees anything. The count of puzzles is the evidence; the order features get
built in is Linear's, and is not kept here.

| Gap | Puzzles that hit it | Workaround in the solution | Where it stands |
|---|---|---|---|
| hand a day's tests to a runner | Day 1 to Day 12 | `aoc/bin/day.sh`: `bsc -o`, then `erl -eval` calling `eunit:test/1` | not a gap in the language. Ticket 24 says any BEAM runner runs a B# test, and EUnit does: [ticket 121](../../wayfinder/issues/121-who-finds-a-modules-tests.md), withdrawn, has the transcripts. `bsc` has no command for the step between. [ENG-1131](https://linear.app/davewil/issue/ENG-1131) |
| measure a string | Day 8 | clause heads count its bytes, `Size(<<_:8, rest>>) -> 1 + Size(rest)` | [ticket 93](../../wayfinder/issues/93-binary-operations-under-a-reserved-qualifier.md) asks for `Binary.Size`, open ([ENG-434](https://linear.app/davewil/issue/ENG-434)). [Ticket 96](../../wayfinder/issues/96-standard-environment-breadth.md) lists `String.Length` among the targets, its name and failure left to a later round |
| take a piece of a string by position | Day 8 | a switch arm sized by names bound before it, `<<_:before, letter:one, _>>` with `var one = 1`, then `ValidateAs<string>` on the byte | [ticket 96](../../wayfinder/issues/96-standard-environment-breadth.md) lists `String.Slice` among the targets, its name and failure left to a later round. [ENG-1170](https://linear.app/davewil/issue/ENG-1170) |

**Gaps the puzzles have closed.** A row moves here when the workaround has left the solution.

| Gap | Puzzles that hit it | What closed it |
|---|---|---|
| split text at a separator | Day 1 and Day 2, through `Input` | `String.Split`, built 2026-12-03 ([F76](../../compiler/features/F76-string-rows.md)). `Input` splits with it and its `using :binary` block is gone. Neither day's own file changed |
| a line of text to an `int` | Day 1, through `Input` | `Int.FromString`, built 2026-12-03 ([F77](../../compiler/features/F77-int-from-string.md), [ENG-462](https://linear.app/davewil/issue/ENG-462)). `Input.Ints` calls it where it called `:erlang.binary_to_integer`. On text that is not a number it raises `(:badarg, text)`: [ticket 123](../../wayfinder/issues/123-what-a-failed-conversion-raises.md) |
| read a file | Day 1 to Day 3, through `Input` | `File.Read`, built 2026-12-03 ([F79](../../compiler/features/F79-file-read.md), [ENG-1128](https://linear.app/davewil/issue/ENG-1128)). `Input` calls it and its `using :file` block is gone; the days after were written with it already there. A file that cannot be read raises `(reason, path)`: [ticket 127](../../wayfinder/issues/127-is-a-standard-operation-ever-written-in-b-sharp.md) |
| sort by something other than the value itself | Day 1, Day 2 | `Enum.SortBy` over a list, built 2026-12-03 ([F78](../../compiler/features/F78-enum-sort-by.md), [ticket 124](../../wayfinder/issues/124-where-sort-by-lives.md), [ENG-453](https://linear.app/davewil/issue/ENG-453)); the days moved onto it on 2026-12-06. Day 1 swapped each `(id, count)` to `(count, id)` and sorted the pairs; it now sorts by the key `(count, id)`, the ID kept in the key so that two IDs seen equally often still come in the order of the IDs. Day 2 turned each colour into its key, sorted, and turned it back; it now sorts by that key |
| number the items of a list | Day 3, Day 4 | `Enum.WithIndex`, built 2026-12-05 ([F80](../../compiler/features/F80-enum-with-index.md), [ticket 126](../../wayfinder/issues/126-numbering-a-lists-items.md), [ENG-1133](https://linear.app/davewil/issue/ENG-1133)); the days moved onto it on 2026-12-06. Day 3 zipped its rows with `List.Seq`, and both days carried a count through the clause heads that walk a line's bytes. Those heads now give a list with one mark to a position, and the list is numbered |
| say what a test expected, and crash when it got something else | Day 1 to Day 7, through `Check` | `test "name" ->` and `assert`, built 2026-12-07 ([F86](../../compiler/features/F86-a-test-is-a-declaration.md), [ticket 133](../../wayfinder/issues/133-a-test-is-a-declaration.md), [ENG-1159](https://linear.app/davewil/issue/ENG-1159)). Every day's tests moved onto it the same day and `Check` is gone. A failure is EUnit's own report, naming the B# expression, what was wanted and what was got, and `assert … raises` gave Day 7 tests for its three raises |
| take the cheapest from a changing collection | Day 12 | `heap<E, P>` with `Heap.FromList`, `Heap.Put` and `Heap.Pop` / `Heap.?Pop`, built 2026-12-12 ([F90](../../compiler/features/F90-a-heap.md), [ticket 142](../../wayfinder/issues/142-is-there-a-priority-queue.md), [ticket 143](../../wayfinder/issues/143-is-a-heap-the-tuple-gb-sets-builds.md), [ENG-1249](https://linear.app/davewil/issue/ENG-1249)); the day moved onto it the same day. Its skew heap, `type Heap = :empty \| (int, Door, Heap, Heap)` with `Merge` and `Push`, is gone, and its search pops `heap<Door, int>` with `Heap.?Pop`. The tests and the answer are unchanged |

Checked on 2026-12-03 with the compiler built at `e2da295`. `String.Split` compiles and runs.
`Enum.SortBy`, `List.SortBy` and `Int.FromString` were each compiled and refused. Reading a file
had no ticket until 120 was raised from this table. Running tests had ticket 24. 121 was raised
with that missed, asked two questions that each rested on a false claim, and is withdrawn.
`Int.FromString` (F77) and `Enum.SortBy` over a list (F78) were built later the same day, and
`Input.Ints` moved onto the first. `File.Read` (F79) followed, and `Input` and `PuzzleText` read
through it. Numbering, the set and reading one key of a map were built on 2026-12-05, and on
2026-12-06 Days 1 to 4 moved onto sorting by a key, numbering and the set. Every day gave the
answers the site accepted, before and after.

**The notes below describe each day as it was first written**, since that is when it met what was
missing. Where a day has changed since, the note says so.

**A dictionary is not in this table.** Day 1's tally is `Map.Update(tally, id, 1, n => n + 1)`
over a `map<int, int>`, read back with `Map.ToList`, and both are built
([F75](../../compiler/features/F75-list-and-map-rows.md)). Reading one key, `Map.Get`, was refused by the compiler built at
`e2da295` and built on 2026-12-05 ([F81](../../compiler/features/F81-the-second-form.md),
[ENG-324](https://linear.app/davewil/issue/ENG-324)). Day 6 is the first puzzle to call it.

Day 1's part two added no row: it is the same ranking read from the other end, and cost one line.

Day 3's part two added none either. It is part one's rule with one condition loosened: any two
trees are a side, where part one took two in one row. The pairs come from one list of positions,
and were first taken by a comprehension with two `when`s in a row. Since 2026-12-06 they are not
listed first: part two counts them in two `List.Fold`s and a clause head with a guard, as the
Day 3 note below says.

**What the puzzles did not need to leave the language for**, since a tally of gaps says nothing
about this.

- **Day 1**: the fold over the IDs, the tally itself, the lambda that swaps a pair, the pipeline
  that reads top to bottom, taking the first three of a list with one clause head,
  `[(_, a), (_, b), (_, c), .._]`, and `raise` for a list too short to have three. Since
  2026-12-06 nothing is swapped: the tally is sorted by a key, the pairs stay `(id, count)`, and
  the head is `[(a, _), (b, _), (c, _), .._]`.
- **Day 2**: everything apart from reading the input and naming a sort key. A program is read
  into a list of colours by clause heads on the binary, `(<<"r", rest>>) -> [0, ..Colours(rest)]`,
  written as a clause block
  ([ticket 110](../../wayfinder/issues/110-an-optional-clause-block.md)), with the last clause
  raising on a letter that is not a colour. Both parts are one walk over that list, and part two
  is the same walk after a sort. Writing part one's distance as zipped pairs also compiles today
  and is parked in [ENG-1116](https://linear.app/davewil/issue/ENG-1116). Since 2026-12-06 the
  sort key is named in one line, `Enum.SortBy(colours, colour => (6 - colour) % 6)`.
- **Day 3**: everything apart from reading the input and the numbering. Every two trees
  in a row come out of one comprehension, three generators and a `when` that compares two of
  the names they bind. A row is read into the columns that hold a tree by clause heads on its
  bytes, as Day 2 read its letters. A position is a pair, and a map takes a pair as its key. The
  edges are filtered by a lambda that closes over that map, and the function it calls takes a
  triple apart in its head, `Below(trees, (r, a, b))`. Two things were refused on the way. A
  `when` cannot call a function, which
  [ticket 114](../../wayfinder/issues/114-comprehensions-revisited.md) decided, so the test for
  a square is a `List.Filter`. And a type prefix inside a tuple pattern, `(int r, binary row)`,
  is refused with a message that says it is not built yet, so the names there are bare. The two
  other ways to look for squares, from each tree at every size and from every position at every
  size, were each run once on a made-up grid, and neither needed anything more. Since
  2026-12-06 the clause heads give one `bool` to a position and the columns that hold a tree
  come from numbering that list, `for (true, c) in Enum.WithIndex(Marks(row))`; and the map is
  a set, as the next note says. Later the same day a benchmark against an Elixir port on the real
  input found two costs in the B# source, and both were taken out. A generator's list is worked
  out again for every value of the generators before it, so `for int a in Cols(row) for int b in
  Cols(row)` read each row once for every tree in it; each part now works out every row's columns
  once, numbered, and reads both the set of trees and the pairs from that. And part two listed
  every side before a filter looked its corners up, because a `when` cannot call a function, and
  that holds for `Set.Has` too (compiled and refused); it now counts the squares in a fold. Part
  one went from 10.9–11.2 ms to 1.0–1.3 ms and part two from 46–53 ms to 22–25 ms on an Apple M4
  and OTP 28.5: in one VM, two warm-up calls, then the median of 17 calls each in a fresh process,
  compile excluded, old and new run twice each.
- **Day 3's map of `true` was not a row above**, because the solution could avoid it. The trees'
  positions were the keys of a `map<(int, int), bool>`, every value `true`, and the map was
  only asked `Map.Has`. The same positions as a list, asked with `List.Contains`, give both
  answers, and part two then takes 2.3 seconds where the map takes 0.2 (measured 2026-12-03 on
  the real input, compile included). A set would say what the map is for. [Ticket 125](../../wayfinder/issues/125-is-there-a-set.md)
  decided on 2026-12-03 that B# has one, and left undecided what it is at run time and what its
  operations are called. Building one from a list and asking whether it holds a value were built on 2026-12-05
  ([F83](../../compiler/features/F83-a-set.md), [ticket 128](../../wayfinder/issues/128-what-a-set-is.md)),
  and Day 3 moved onto them on 2026-12-06: the trees are a `set<(int, int)>` asked with `Set.Has`
  ([ENG-1132](https://linear.app/davewil/issue/ENG-1132)). The 2.3 and 0.2 seconds are the map's,
  compile included, and were not taken again with the set.
- **Day 4**: everything apart from the numbering and what every day's tests go through. It is the first day to call `File.Read`
  itself: part two wants the file as one barcode with its lines joined, and the clause heads that
  read a barcode's bytes step over a newline, so nothing is joined. A colour
  is one clause each, as Day 2 read its letters, and the last clause raises, so a character that
  is none of them stops the run. A count of instructions is tried from 1 up by two functions
  that call each other, and whether it fits is decided in a clause head that asks for two equal
  numbers, `Settle(asked, == asked, _, count)`.
  A remainder, `at % count`, is written inside a comprehension and inside a map's key. Part one
  was first written comparing every two readable positions in one comprehension with three
  `when`s, and that gave the accepted answer; part two's barcode has 20000 positions, so both
  parts count instead. Since 2026-12-06 the clause heads give one number to a position, a
  colour's or `-1` where it cannot be read, the list is numbered with `Enum.WithIndex`, and the
  remainder sits inside a set's element where it sat inside a map's key.
- **Day 4 counted different things with a map of `true` too**, and it was not a row above for the
  reason Day 3's was not. How many different `(instruction, colour)` pairs there are was
  `Map.Size(Map.FromList([... , true) ...]))`. Sorting the pairs and walking them is the way
  without a map; it was not written or run. It was a second use for the set that ticket 125 decided on; on 2026-12-06 it moved onto `Set.FromList` and then `Set.Size(Set.FromList([...]))` once F84 ([ticket 130](../../wayfinder/issues/130-set-size-union-and-to-list.md)) added `Set.Size`.
- **Day 5**: everything apart from what every day's tests go through. A button is a union of
  tagged tuples and two atoms, `type Button = (:append, string) | (:times, int) | ... | :oct |
  :bksp`, and what a press does is one clause to a kind of button, with the screen showing 0 a
  clause of its own. A button's name is read by clause heads on its text: two whole names, two
  that begin with a sign and bind the number after it, and a last one that splits at the arrow
  and takes the one piece or the two in a list pattern. A number becomes text in a template,
  `$"{shown}{digits}"`, and text a number with `Int.FromString`; swapping digits is
  `String.Replace` between the two. Part two goes on until a round reaches nothing new, as two
  functions that call each other, and a press that would show a fifth digit is undone by two
  guarded clauses. Both parts compiled and passed on the first run.
- **Day 6**: everything apart from what every day's tests go through. It was the first day written
  with a set, and the first to read one key of a map, both built the day before: the lights still in the grid are
  a `set<int>` asked with `Set.Has`, and a light's neighbours are `Map.Get(wired, light)`. A
  light with four neighbours is a list pattern of four, `[a, b, c, d]`, and the corners are picked
  out by a pattern in a comprehension's generator, `for (light, [_, _]) in Map.ToList(wired)`.
  The nearest corner is taken with `Enum.SortBy`. A way round the grid is a tuple of six numbers
  under a name of its own, `type Way`. One line was refused on the way: a `when` that called a
  function, which [ticket 114](../../wayfinder/issues/114-comprehensions-revisited.md) decided,
  so whether the pinned lights fit is a `List.Filter`. The pinned lights and their places are
  the puzzle's and are read from a file that is not committed, `pins.txt` beside the input, and
  `example2.txt` for the test.
- **Day 7**: everything apart from what every day's tests go through. Part one was first written
  by following the shovel's rule back through the names it mentions, and that was accepted. Part
  two cannot be done that way: the X is pinned only by 610 of the 812 lines taken together, with
  names nothing places cancelling out. Both parts are now one solver, Gaussian elimination in
  whole numbers: each line is an equation over places, kept as a `map<string, int>` of
  coefficients and its two right-hand sides, and a name is cancelled from one equation by another
  by cross-multiplying, then dividing by what the numbers share. B# has no fraction, and needed
  none, since its integers have no size limit. Before that, part two had a solver that placed one
  name at a time, reading an offset either way and a halfway from any two of its three places. It
  placed 287 names and stopped short of the X. It is the first day to ask `Map.Has` and `Map.Size`
  in a clause guard, which [F85](../../compiler/features/F85-a-standard-operation-in-a-guard.md)
  built the day before. Lines are read by clause heads on a line's words,
  `Read([name, "is", "between", a, "and", b])`. One line was refused on the way: a guard that
  called one of the day's own functions, so the equation is taken apart in the clause head and
  the guard asks `Map.Has` of the map directly. Part two gives no worked example, so its tests
  read instructions written into the test file rather than a file beside it, and there are
  more than two: one solved backwards, one knot like the input's, and one line that repeats
  what is known. The solver's three raises (two lines that disagree, a place asked for that is
  no whole number, a place nothing pins down) were first run by hand from `erl`, and this note
  said a test could not expect a raise. That was wrong: a foreign `:erlang.apply` declared with
  a `foreign_error` channel catches one ([ticket 133](../../wayfinder/issues/133-a-test-is-a-declaration.md)).
  Since F86, the same evening, the day's tests cover all three with `assert … raises`.
- **Day 8**: everything apart from measuring the seed and taking a letter out of it, and what
  every day's tests go through. The long string is never built: each letter of the password is
  followed back to the earlier letter it was copied from, until it is in the seed, which takes a
  few steps however far out it lies, so part two is part one a hundred million million places
  further on and cost one argument. The step that wrote a place is found by counting up from 1,
  about fourteen million steps a letter for part two, and the day runs in about a second. The
  letters are joined by a template in a `List.Fold`, so building a binary
  ([ticket 90](../../wayfinder/issues/90-building-a-binary.md)) was not needed. Taking a letter
  out is the first use of [ticket 135](../../wayfinder/issues/135-a-switch-arm-sized-by-an-outer-name.md),
  decided the same day: a switch arm sized by names bound before the switch. Both answers were
  checked against a separate Python program, which was itself checked against the string built
  step by step for its first 20,000 letters.
- **Day 9**: everything apart from what every day's tests go through. The unknowns are the
  sides between tiles, not the tiles: a side is crossed by a trace or not, and one fact serves
  both tiles beside it. Facts wait in a list, and writing one down looks again at the two tiles
  beside it, so the day is a single recursive function over that list. A tile is read by eight
  clause heads on its byte, as Day 3's are. What is known of a side is `bool | :open`, and a
  shape's print time is six clause heads over the four, with a last clause the checker requires
  for every list that still holds an `:open`. Part two runs the same list with one more rule: the
  crossed sides make paths, held in a map from each end to the other, and the side that would
  close a path before it holds every trace is uncrossed. The two rules decide every side of the
  input, so nothing is guessed, and both parts run in about a second. A board that contradicts
  itself raises one `:contradiction`, because which rule meets it first depends on the order facts
  are taken in. Joining three lists of facts takes two nested `List.Concat`s. That works, so it is
  no row in the table, but `[..near, ..far, ..rest]` would read in the order the facts are queued:
  C# allows a spread anywhere in a collection expression, and B# only last
  ([ENG-1177](https://linear.app/davewil/issue/ENG-1177)). Both answers agree with a throwaway
  Python program, not kept in this repository, that settles the board by sweeps and union-find.
- **Day 10**: everything apart from what every day's tests go through. Every maze holds one robot
  and one shelter, measured before anything was written, so in part one no robot is in another's
  way. One flood from every shelter at once writes down each tile's distance home and the shelter
  it was reached from, and what part one rests on is checked: a region with no robot, two floods
  that meet, a robot the flood never reaches, and two robots reached from one shelter each raise.
  Part one adds up the robots' distances. Part two sends every instruction to every robot, so it
  searches where all of a region's robots can be at once, by A*: no way home is shorter than the
  furthest robot's distance, which the flood already gave. B# has no priority queue, and the
  search needs none. A place's weight never falls from one place to the next, so a map from weight
  to the places of that weight, read by counting the weight up, takes the lightest first. It looks
  at about a third of a million places and the day runs in under two seconds; for a region of two
  robots, searching without the distances looks at 1.25 million. It is the first day to call
  `Enum.Max` ([F89](../../compiler/features/F89-enum-pairs.md)). Two refusals shaped it, neither a
  gap: a pattern cannot also name the whole (`(r, c) as at`), and `Map.Get` is refused in a guard,
  which [ticket 132](../../wayfinder/issues/132-a-standard-operation-in-a-guard.md) held back
  until a program needed it. This one wanted it to pass over a place since reached more cheaply,
  and carries a second function with seven parameters instead
  ([ENG-1203](https://linear.app/davewil/issue/ENG-1203)). That refusal also says a guard "cannot
  call a function", which stopped being true when ticket 132 allowed five
  ([ENG-1204](https://linear.app/davewil/issue/ENG-1204)). Both answers agree with throwaway
  Python programs, not kept in this repository; part two's was checked on regions 3 and 4 against
  a search without the distances.
- **Day 11**: everything apart from what every day's tests go through. A line is read by matching
  its words, split at spaces, against six list patterns of string literals, one for each kind of
  step with and without each condition, and part one is a `List.Fold` over the parsed program.
  Part two runs the same program over spans of numbers: a condition cuts a span at its threshold,
  and adding or taking from a number shifts or turns it round, each one start to one end, so every
  span that ends holding 2026 is one location. A list of spans never finished. Fewer than 120
  differ at any line, but by the last they stand for 1.4 * 10^14, so they are kept as a count of
  each in a `map<Span, int>`, and the day runs in a few seconds. B# has no infinity, so the run
  starts from one span just wide enough for every start that could end at 2026. Two things were
  spelled differently and neither is a gap: a parameter cannot be called `test`, a keyword since
  F86, and refused only as `syntax error before: test`; and there is no `++`, so the two halves
  of a cut span are joined with `List.Concat`. Both answers agree with a throwaway Python program,
  and part two's also with one that runs the program backward from 2026, neither kept in this
  repository.
- **Day 12**: everything apart from the priority queue. The map is ten nested grids of 19, far
  too wide to draw, so a room at a level is known only by what crossing it costs from each side
  to each other side, counted over its grid of rooms from the level below. One search counts
  every level: a floor cell is a block that costs nothing to cross, and a wall one that cannot
  be crossed. A big block opens all along its sides, so each crossing is counted twice, from the
  middle of a side to the middle of another (a walk that exists) and from anywhere along one side
  to anywhere along another (a bound no walk beats). The program answers only when the two agree,
  and they do on the example and the input; on made-up schematics they often differ, and a test
  holds one where they do. Dijkstra's search needs the cheapest door next, and one step can cost
  millions, so Day 10's map from cost to places does not serve. A skew heap was written in the day
  as a recursive type, `type Heap = :empty | (int, Door, Heap, Heap)`, until `heap<E, P>` was built
  the same day; the search now keeps its waiting doors in a `heap<Door, int>`.
  A room's name is one byte, read by `<<"Room \"", name:8, "\":">>` in a clause head, and the
  grid of names stays as bytes, so no piece of a string is taken. A clause block does not bind
  the signature's parameter names, so each catch-all names its own argument. The answer agrees
  with a throwaway Python program, checked against a search over every room of the map on the
  first two levels, not kept in this repository.
- **Days 4, 5 and 6 moved onto `Set.Size`, `Set.ToList` and `Set.Union`** on 2026-12-06 once
  [F84](../../compiler/features/F84-set-size-union-and-to-list.md) ([ticket 130](../../wayfinder/issues/130-set-size-union-and-to-list.md),
  [ENG-1145](https://linear.app/davewil/issue/ENG-1145)) built them over `erlang:map_size/1`,
  `maps:keys/1` and `maps:merge/2`. Earlier the same day they had reached through `Map.Size`,
  `Map.Keys` and `Map.Merge` because a set is a map underneath
  ([ticket 128](../../wayfinder/issues/128-what-a-set-is.md)). Days 5 and 6 also dropped their
  helper-function trampolines (`Onward`, `Settle`, `Shift`, `Beside`, `Cross`, `Reach`) in favour
  of `var` local bindings.

## Before any puzzle: what the tooling needed

Measured 2026-12-02. Three programs had to exist before Day 1 could start, and each one left the
language to do its job. Where a day's solution goes through one of them, as every day does through
`Input` and `day.sh`, that is in the table above. The rest is here.

**Reading an input: [`Input/input.bs`](Input/input.bs).** In August the finding was that *B# can
express the computation and cannot read the question*. That is no longer true, and it is not yet
free. Checked on 2026-12-03 against inputs already in the repository: `Ints` over the 2019 Day 1
input sums to 10077676, which is what `awk` gives, and `Lines` over the 2025 Day 1 input returns
4,732 lines, which is what `wc -l` gives. A path that cannot be read crashes naming
it, `enoent "nowhere.txt"`, with exit 1, and a file that is not UTF-8 with `input_is_not_utf8`.

| Step | What `Input` does today | Where it stands |
|---|---|---|
| read the file | `File.Read(path)` | built — [F79](../../compiler/features/F79-file-read.md), [ticket 120](../../wayfinder/issues/120-reading-a-file.md). Before that, `using :file { (:ok, binary) read_file(binary path) }` |
| bytes to text | `ValidateAs<string>` on the file's bytes, raising when they are not UTF-8 | built |
| split into lines | `String.Split(text, "\n")`, then `List.Filter` to drop the empty pieces | built — [F76](../../compiler/features/F76-string-rows.md) |
| split into groups of lines | `String.Split(text, "\n\n")`, the line split on each piece, then `List.Filter` to drop a piece with no line in it | built — F76. Added 2026-12-03 for Day 3's ten worked examples |
| a line to an `int` | `Int.FromString(l)` | built — [F77](../../compiler/features/F77-int-from-string.md); [ticket 123](../../wayfinder/issues/123-what-a-failed-conversion-raises.md) says what it raises. Until 2026-12-03 this was `using :erlang { int binary_to_integer(binary b) }` |

**What moving `Input` to `String.Split` cost, and what it found** (2026-12-03).

- `Input` lost its `using :binary` block and an error arm that could not be reached. It gained the
  UTF-8 check, because `String.Split` takes `string` and a file arrives as `binary`. That check's
  error arm can be reached, and is tested.
- `Lines` returns `list<string>` where it returned `list<binary>`. Day 1 and Day 2 did not change:
  a `list<string>` goes where a `list<binary>` is asked for, and Day 2 still binds each line as
  `binary` and reads it with clause heads on its bytes.
- `String.Split` keeps the empty pieces, the one after a file's last newline among them.
  `:binary.split/3` had an option that dropped them. Here that is a `List.Filter`.
- A comprehension cannot bind a `string`. `[l for string l in lines]` is refused with *`string`
  cannot name a pattern*, and the message goes on to say why and that matching one is not built.

**Turning a puzzle page into text: [`../tools/PuzzleText/puzzle_text.bs`](../tools/PuzzleText/puzzle_text.bs).**
It cuts the page
at every `<` and walks the pieces through five states, and which step a piece takes is decided by
clause heads on the tag's own spelling: `Step(:part, "/p", _, out)`,
`Step(:part, <<"h2", _>>, text, out)`. That part is the language doing what it was designed for.
Everything that touches the text itself is OTP's:

| Step | What `PuzzleText` does today | Where it stands |
|---|---|---|
| cut the page at every `<` | `:binary.split/3`, through `ValidateAs<list<binary>>` and an error arm that cannot be reached | `String.Split` would do it today. Left on OTP until the two rows below can move with it, so the module changes once: [ENG-1123](https://linear.app/davewil/issue/ENG-1123) |
| cut a piece at its first `>` | `:binary.split/2`, the same way | no row: ticket 96's roster names none that cuts at the first separator only. `String.Split` cuts at every one, and putting the rest back together needs `String.Join`, which is in that roster and not built ([ENG-455](https://linear.app/davewil/issue/ENG-455)) |
| decode `&lt;` and the other four entities | `:binary.replace/4`, five times in a pipeline | `String.Replace` is built ([F76](../../compiler/features/F76-string-rows.md)) and takes a `string`; the module has not moved onto it. It replaces every occurrence: [ticket 122](../../wayfinder/issues/122-string-replace-every-occurrence.md) |
| read the page, write the text | `File.Read`, `:file.write_file/2` | reading is built: F79. Writing has not been asked |

One thing it tripped on: a foreign parameter cannot be called `with`, because `with` is a keyword.
The compiler said *syntax error before: with*, which is accurate and does not say why.

**Running a test: [`../bin/day.sh`](../bin/day.sh) and `test "name" ->`.**
[Ticket 24](../../wayfinder/issues/24-testing-story.md) says a test is ordinary B#, that its crash
is the assertion, and that any BEAM runner runs it. Measured, that holds: EUnit finds and runs a
B# test that takes no arguments and is named for it, `Sum_test`. The transcripts are in
[ticket 121](../../wayfinder/issues/121-who-finds-a-modules-tests.md), which is withdrawn.

The tests here are that shape since 2026-12-03
([ENG-1122](https://linear.app/davewil/issue/ENG-1122)). `PartOne_test` takes no arguments, names
the worked example it reads, and returns `:ok` or crashes. `day.sh` compiles the day and hands its
module to EUnit, with the day's directory as the working directory, so a test writes
`"example.txt"` and no path. Since 2026-12-07 a test is written `test "part one, on the worked
example" ->` with `assert` lines ([F86](../../compiler/features/F86-a-test-is-a-declaration.md)),
and the compiler emits that same shape, `'part one, on the worked example_test'/0`. Before that day each test took the example's path and returned a
verdict, and `day.sh` found the tests with `bsc --api` and read what each one printed. A part that
crashes is still exit 1.

What is left outside the language, measured 2026-12-03 on OTP 28.5 with eunit 2.10.3. A line
says so where `test-tooling.sh` holds it on every run. The rest was measured by hand.

- **`day.sh` catches two things EUnit calls green.** Handed a module, EUnit never runs or
  mentions a function named `..._test` that takes an argument, and for a module with no test it
  prints *There were no tests to run* and answers `ok`. The script reports each and exits 1, and
  `test-tooling.sh` holds that much.
- **A failing test is printed in Erlang's notation**, as EUnit's own report:
  `**error:{assertEqual,[…{expression,"PartOne(\"example.txt\")"},{expected,7},{value,6}]}`, which
  `test-tooling.sh` holds. The expression is the B# source since F86; the values are still
  Erlang's. It is a cost with no workaround in a solution, so it is here and not in the table:
  [ENG-1131](https://linear.app/davewil/issue/ENG-1131) lists it.
- **The stack frames of a wrong answer name the test's file and line** since F86, because the
  assertion is the test's own code. Before it they named `Check`'s line, since a test's call to
  `Check` was a tail call and the BEAM keeps no frame for one.
- **A missing worked example says which file, in Erlang's notation.** The test crashes with
  `**error:{enoent,<<"example.txt">>}`, which `test-tooling.sh` holds: `Input` reads through
  `File.Read` ([F79](../../compiler/features/F79-file-read.md)), which raises OTP's reason and
  the path. Until 2026-12-03 it read through `:file` and the crash,
  `{case_clause,{error,enoent}}`, named no file. Before the
  conversion `day.sh` looked for `example.txt` itself and said to copy it out of `puzzle.md`. A
  test names its own file now, so the script does not know which to look for.
- **A test that runs longer than five seconds is stopped.** EUnit reports it `*timed out*`, does
  not run the tests after it in the module, and prints *One or more tests were cancelled*. The
  test slept for six seconds.
- **A test file with nothing in it crashes the compiler**, where a diagnostic was owed. So does one
  that is only a comment. [ENG-1129](https://linear.app/davewil/issue/ENG-1129).

**One error message sent you the wrong way, and no longer does for these.** Until 2026-12-03
`Int.FromString(s)` was refused with *Int is called but never imported: add `using Int`*, and
`Enum.SortBy(xs, f)` and `File.Read(path)` with the same words about `Enum` and `File`. A
qualifier is not reserved until a row under it is built, so the compiler took each for a module
of yours. F76, F77, F78 and F79 reserved `String`, `Int`, `Enum` and `File`, and an operation one
of them lacks now gets the accurate message, *`File` has no operation of that name*, as `Map.Get`
and `List.SortBy` do under theirs.

## The 2026 inputs and puzzle text are not in this repository

Advent of Code asks that a posted repository include neither the puzzle text nor your inputs, and
this one is public. `puzzle.md`, `input.txt`, `example*.txt` and `pins.txt` under any `aoc/YEAR/DayNN/` are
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
`fetch.sh`, `Input` and `PuzzleText`, each driven from its command line with made-up days
and a made-up page, and with a `curl` that makes no request. `bin/verify.sh` does not run it. Run
it after changing any of the four, or how a test compiles.
