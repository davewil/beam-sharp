# 140 — Is `==` or `!=` between two types that share no value refused?

Type: grilling
Status: open — [ENG-1211](https://linear.app/davewil/issue/ENG-1211)
Raised 2026-12-11 from the five-language comparison of the AoC 2026 solutions, which probed the
committed B# one edit at a time on 2026-12-10. Blocked by: —

## Why this is raised

[Day 10](../../aoc/2026/Day10/day10.bs) reads a region into marks and keeps the tiles that are
not walls:

```csharp
type Mark = :wall | :open | :robot | :shelter

private Region Read(list<string> rows)
Read(rows) ->
    var marks = [((r, c), mark) for (row, r) in Enum.WithIndex(rows) for (mark, c) in Enum.WithIndex(Marks(row))]
    var open = Set.FromList([at for (at, mark) in marks when mark != :wall])
    var robots = [at for (at, :robot) in marks]
```

Drop one letter from the tag:

```csharp
    var open = Set.FromList([at for (at, mark) in marks when mark != :wal])
```

`bsc` prints nothing and exits 0. No `Mark` is `:wal`, so the comparison is true for every tile,
and the emitted module differs from the committed one by that one atom:

```erlang
Open = bs@Set@FromList@1([At || {At, Mark} <- Marks, Mark =/= wal]),
```

Every wall is now open ground. Take a made-up maze, one robot `@` and one shelter `S` with a wall
between them:

```
#####
#@#S#
#.#.#
#...#
#####
```

`Moves` answers 6 from the committed day and 2 from the misspelt one. TypeScript 6.0.3 refuses
the same edit in the comparison's port of the day: *"the types 'Mark' and '"wal"' have no
overlap"*.

B# already refuses that misspelling in two other places. Where a `Mark` is built, in the same
file's `Marks`:

```csharp
    (<<"#", rest>>) -> [:wal, ..Marks(rest)],
```

```
day10.bs:208:5: error: Marks returns a value its signature does not declare
  not covered by the declared return type:
    [:open | :robot | :shelter | :wall, ..] | [:wal, ..]
  If `list<Mark>` is what you meant, fix the clause, not the signature.
  no signature is offered: what the clauses return has no spelling as a type yet.
```

And where one is looked for, which [ticket 118](118-the-list-and-map-rows-that-need-a-decision.md)
Q5 decided on 2026-10-21 and [F75](../../compiler/features/F75-list-and-map-rows.md) built:

```csharp
public bool AnyWall(list<Mark> row)
AnyWall(row) -> List.Contains(row, :wal)
```

```
error: AnyWall has List.Contains look for :wal in a collection whose elements are :open | :robot | :shelter | :wall
  argument 2 can never equal one of them, so the answer is fixed
  before the program runs.
```

`==` has the rule for one pair of types and no other. `pence == 0.0` over an `int` is refused as
`mixed_operands` ([ticket 80](80-does-an-int-flow-where-a-float-is-expected.md)), and
[LANGUAGE.md](../../LANGUAGE.md) §4 gives the reason in these words: *"`0 == 0.0` would be a
comparison that is always false"*.

What `bsc` says today to the same misspelt tag everywhere else, each one compiled on 2026-12-10:

| Where `:wal` is written | `bsc` today |
|---|---|
| a clause head, a switch arm, or a generator's pattern (`(at, :robt)` on `Read`'s next line) | warning: the pattern matches nothing. The generator's is [ticket 114](114-comprehensions-revisited.md)'s |
| `when mark == :wal` on a clause or a switch arm | warning: the guard admits nothing |
| `when mark == :wal` in a comprehension | nothing. [ENG-575](https://linear.app/davewil/issue/ENG-575) is the warning a `when` that admits nothing still waits for |
| `mark == :wal` in a body | nothing |
| `mark != :wal`, in a body or after any `when` | nothing. On a clause or an arm, the clause after it is warned unreachable when there is one |
| `assert Cost(:wall) == :nothing` in a test, an `int` against a tag | nothing. The test fails when it runs |

No ticket decides the rows that say nothing. [Ticket 16](16-ad-hoc-polymorphism.md) §3 decided
what `==` means, the BEAM's `=:=`, and §2 restricted `<`, `>`, `<=` and `>=` to operands of the
same type. Neither says what `==` does with two types that cannot meet.

## Q1

**Is `==` or `!=` refused when its two sides' types share no value, as `List.Contains` refuses a
value its list cannot hold?**

Under yes the misspelt line stops the compile. This message is proposed, in the words of the two
refusals above, and no compiler prints it yet:

```
day10.bs:78:67: error: `!=` in Read compares :open | :robot | :shelter | :wall with :wal
  no value is both, so `!=` is always true here and the answer is fixed
  before the program runs.
```

The compiler delta is all in `bs_check` and `bs_diag`:

- **The check, in `op_result/5`.** That function holds both operand types for every binary
  operator. For `==` and `!=` it refuses when both types are inhabited, neither holds one of the
  declaration's type variables, and `bs_types:intersect/2` of the two is `none`. `sought_diags/6`
  applies that same test for `List.Contains` today, `holds_variable/2` included.
- **One clause in `mixed_pair/1`.** A guard is typed for refusals through `mixed_guard_diags/3`,
  which keeps only what `keep_from_guard/1` lets through. The new clause carries the refusal to a
  clause's guard, a switch arm's and a comprehension's `when`. The Day 10 line is the third.
  Beside the error the warning for a guard that admits nothing is withheld, as it is beside
  `mixed_operands`.
- **`assert a == b`.** It reaches the checker as a node of its own, and `assert_diags/4` types
  the two sides and compares nothing. Under yes it asks the same question, since a test that
  compares an `int` with `:nothing` cannot pass.
- **The diagnostic.** One `bs_diag` tag with its message and term-channel entry, a `diagnoses:`
  block in LANGUAGE.md beside `mixed_operands`, and tests through `bsc` at each site: a body, the
  three guards and an `assert`.

The question is asked of the types the checker holds at that point, so yes reaches past tags.
Each of these compiles today and would be refused:

```csharp
type Way = :up | :down | :left | :right

public bool Same(Mark mark, Way way)
Same(mark, way) -> mark == way            // a Mark and a Way have no tag in common

type Octet = int where value >= 0 and value <= 255

public bool Full(Octet n)
Full(n) -> n == 256                        // List.Contains(ns, 256) over list<Octet> is refused today

type Verb = "GET" | "POST"

public bool Reads(Verb verb)
Reads(verb) -> verb == "GTE"

public bool IsRoot(string id)
IsRoot(id) -> id == 0

public bool Blocked(Mark mark)
Blocked(:wall) -> true
Blocked(mark)  -> mark == :wall            // the first clause took :wall, so mark is :open | :robot | :shelter
```

These still compile, because the two sides can meet: `t == :wall` over a `term`, `mark == a` over
an `atom`, a `Mark` against `:open | :robot`, `Map.Has(reached, at) == false`, and `a == b` over
one type variable or over two. A variable has no shape until a caller picks one, which is F75's
reason for `List.Contains` too. `pence == 0.0` keeps the message it has, which names the
conversion.

Under no, nothing changes, and a misspelt tag after `!=` stays silent at every site.

## What a yes costs today's programs

A throwaway copy of the compiler, never in this repo, printed both operand types at every `==`,
`!=` and `assert … ==`, and whether the two share a value.

- **AoC 2026, Days 1 to 10 and `Input`.** 53 comparisons: 19 `==`, 9 `!=` and 25 in an `assert`.
  All 53 share a value, and none has a `term` or a bare `atom` on either side. The two widest
  pairs are in Day 9. `Counted` compares a `:false | :open | :true` with a `bool`, and `Printed`'s
  `mark != :blocked` compares a `:blocked | :damaged | list<bool>` with one of its own tags. Both
  still compile under yes.
- **`compiler/examples`.** The 36 module directories `check-examples.sh` compiles hold one `==`
  between two expressions, `Set.Has(trees, at) == false` in Grove's `Unblocked`.
- **The seven exemplars** stop at their front walls before a body is typed, so they were read by
  grep. 25c compares a byte with an integer literal after `!=` on two guard lines, and no
  exemplar writes `==` between two expressions.
- **LANGUAGE.md's `csharp` blocks** hold five lines with `==`, read by eye. None compares across
  types.

No program in the repo compares two types that share nothing on purpose, and a yes turns none of
them red. Not measured: the programs inside `compiler/test`, which a build runs in full and reads
red by red.

## Not asked here

- **A pattern that matches nothing.** [Ticket 114](114-comprehensions-revisited.md) made a
  generator's a warning, as a vacuous switch arm's is. This ticket leaves that alone.
- **A `when` that admits nothing.** [ENG-575](https://linear.app/davewil/issue/ENG-575) would
  warn for `when mark == :wal` in a comprehension. It never fires for `!=`, which admits
  everything, and never in a body.
- **`<`, `>`, `<=` and `>=`.** Their rule is same type, not shared value. `n > 0` over an
  `int >= 1` shares no value with `0` and is an ordinary guard, three times in the examples.
  [Ticket 16](16-ad-hoc-polymorphism.md) §2 decided that rule and it is not built: `n < mark`
  over an `int` and a `Mark` compiles today. That debt is
  [ENG-1212](https://linear.app/davewil/issue/ENG-1212), filed 2026-12-11.
- **A type variable against a literal**, `x == 3` over a `T`, is
  [ENG-366](https://linear.app/davewil/issue/ENG-366), the unbuilt guard half of ticket 27 §2.
