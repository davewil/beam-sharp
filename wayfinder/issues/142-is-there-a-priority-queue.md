# 142 — Is there a collection that hands back its smallest element?

Type: grilling
Status: resolved 2026-12-12 — [ENG-1248](https://linear.app/davewil/issue/ENG-1248)
Raised 2026-12-12 by David, after [AoC 2026 Day 12](../../aoc/2026/Day12/day12.bs) wrote a skew heap
of its own; one round, one question
Blocked by: —

## Why this is raised

Day 12 is Dijkstra's search, run thousands of times over 19 by 19 grids whose steps cost anything
from 0 to millions. It wants one thing of a collection, many times: the cheapest door still
waiting. Day 10 needed no such thing, because each of its steps costs 1, so a map from cost to
places, read by counting the cost up, served. Day 12's costs leap, so it carries a heap of its
own, written as a recursive type:

```csharp
type Heap = :empty | (int, Door, Heap, Heap)

private Heap Push(Heap h, (int, Door) move)
Push(h, (cost, door)) -> Merge(h, (cost, door, :empty, :empty))

private Heap Merge(Heap a, Heap b)
Merge(:empty, b) -> b
Merge(a, :empty) -> a
Merge((ka, da, la, ra), (kb, db, lb, rb)) when ka <= kb -> (ka, da, Merge(ra, (kb, db, lb, rb)), la)
Merge(a, (kb, db, lb, rb))                              -> (kb, db, Merge(a, rb), lb)
```

It is short, and the checker proves `Merge` total with no catch-all. But it is a helper standing in
for a missing operation, so [the AoC README](../../aoc/2026/README.md) gives it a gap row, the
first since Day 8. Every later search whose steps are not all one cost would carry it again.

**No ticket decides whether B# has one.** Searched 2026-12-12:

- `wayfinder/issues/`, `LANGUAGE.md`, `CONTEXT.md`, `STANDARD-ENVIRONMENT.md` and
  `compiler/features/` for `priority queue`, `PriorityQueue`, `pqueue`, `heap`, `gb_sets`,
  `gb_trees`, `take_smallest`, `ordered set` and `smallest`. The only hit naming a collection is
  ticket [125](125-is-there-a-set.md)'s own list of what it searched for; `heap` otherwise hits
  only "cheap";
- ticket [96](96-standard-environment-breadth.md)'s roster, which names no ordered collection;
- Linear's project for `priority queue` and `gb_sets`. No issue asks for one.

Measured on the compiler trunk has at `7a3ad752`, OTP 28:

| Written | The compiler says |
|---|---|
| `heap<Retry>` as a type | *"no type named heap takes a type argument"*, naming `list<T>`, `option<T>` and `result<T, E>` |

## What an author can write today

Three ways, each a version of Day 12 that gives its answer, 886941768387302. The times are one
`bsc` call each, compiling the day and running part one on the real input, best of two.

| Waiting doors kept in | Time | What it costs the day |
|---|---|---|
| the skew heap above, as committed | 2.4 s | the type and seven lines, carried by the day |
| a list kept sorted, each door put in by walking to its place | 2.7 s | three lines. Putting one in walks the list, so its cost grows with the doors waiting; Day 12's grids are small enough not to show it, and nothing larger was measured |
| OTP's `gb_sets`, through `using :gb_sets { … }` | 5.0 s | the type: the set is `term`, so nothing stops a door of the wrong shape going in |

The foreign route compiles as written:

```csharp
using :gb_sets {
    term empty()
    term add((int, Door) x, term s)
    bool is_empty(term s)
    ((int, Door), term) take_smallest(term s)
}
```

`take_smallest`'s return is checked as a pair of a pair on every call (F42's guard, `is_tuple` and
`tuple_size` twice), and what is inside the door is not checked at all.

So the heap is fastest and is written by hand. The sorted list is nearly as fast here, on grids
of 361 blocks. The OTP set is the slowest, and loses the element type.

## Round 1

One question. Everything about such a collection exists only under a yes to it, so it is held below
and not asked beside it.

**Q1. Is there a collection that hands back its smallest element, and the rest?**

A webhook service that retries failed deliveries, written as it would be under yes. The spelling
`heap<T>`, `Heap.Put` and `Heap.?Take` is a placeholder; the names are held, as ticket 125 held
`Set`'s.

```csharp
module Retries

// A webhook delivery that failed, waiting for its next attempt: when it is
// due, in milliseconds, and the delivery's id.
type Retry = (int, string)

// The deliveries due by `now`, earliest first, and the retries still waiting.
public (list<string>, heap<Retry>) Due(heap<Retry> waiting, int now)
Due(waiting, now) -> Heap.?Take(waiting) switch {
    ((at, id), rest) when at <= now => Then(id, Due(rest, now)),
    _                               => ([], waiting)
}

private (list<string>, heap<Retry>) Then(string id, (list<string>, heap<Retry>) later)
Then(id, (due, left)) -> ([id, ..due], left)

// A failed delivery waits again, a minute later each time it fails.
public heap<Retry> Failed(heap<Retry> waiting, string id, int now, int attempt)
Failed(waiting, id, now, attempt) -> Heap.Put(waiting, (now + 60000 * attempt, id))
```

Under yes this compiles, and Day 12's search loses `Heap`, `Push` and `Merge`:

```csharp
private map<Door, int> Search(map<Cell, Costs> blocks, heap<(int, Door)> waiting, map<Door, int> reached)
Search(blocks, waiting, reached) -> Heap.?Take(waiting) switch {
    :nothing                                     => reached,
    ((_, door), rest) when Map.Has(reached, door) => Search(blocks, rest, reached),
    ((cost, door), rest)                         => Search(blocks, List.Fold(Next(blocks, door, cost), rest, (h, move) => Heap.Put(h, move)), Map.Put(reached, door, cost))
}
```

Under no, `Retries` is refused as it is today, *"no type named heap takes a type argument"*, and
Day 12 keeps its heap and its gap row, which becomes *not a gap*, a thing a program writes.

A no is defensible. Elixir's standard library has no priority queue either, and Day 12 shows that
the hand-written one is short, fast and proved total. A yes says that the second program to need
one should not write it again.

Compiler delta under yes:

- `bs_check:stratum_one/0` gains `heap => {parametric, ['T'], …}` beside `set`, which ticket
  [128](128-what-a-set-is.md) made the map OTP's `sets` builds.
- `'Heap'` joins `bs_check:reserved_qualifiers/0`, so an author's module of that name stops
  compiling (96 Q6), and `check-reserved-qualifiers.sh` gains a line for it.
- Rows in `bs_check:declared_rows/0`, each an OTP function that already does the work
  ([96](96-standard-environment-breadth.md) Q1): a put, `{gb_sets, add_element}` with its
  arguments the other way round, `[2, 1]`, as `Set.Has` turns `maps:is_key/2`; a build from a
  list, `{gb_sets, from_list}`; and a take, `{gb_sets, take_smallest}`, which crashes on an empty
  one, with a second form answering `:nothing`, as F81 gave `Map.?Get`. The second form is
  `generated`, a `gb_sets:is_empty/1` test before the take.
- Tests at the CLI boundary for each row and its refusals, and a §8 entry in `LANGUAGE.md`.
- **What the alias's body is, is the first question held, and this delta is
  incomplete until it is answered**, as it was for ticket 125. Read as OTP's own shape, a size
  and a tree, `(int, Tree)` with `Tree = :nil | (T, Tree, Tree)`, it is a recursive type the
  algebra already carries, and the entry is one line; but then a program can take a heap apart in
  a pattern, as ticket 125's `Spoiled` put a `false` into a set. Read as a part of its own,
  every site that enumerates the parts gains one, as each did for functions in F46.

### Held under yes

Each is a question only once the collection exists, and each follows the answer to Q1:

- **What `heap<T>` is to the checker**, as in the last item of the delta above.
- **Its names**, the type's and the three operations', with the rest of ticket 96's roster. C#
  says `PriorityQueue<TElement, TPriority>`, `Enqueue` and `Dequeue`; OTP says `gb_sets`, `add` and
  `take_smallest`; `queue` is OTP's first-in-first-out queue and is not this.
- **Whether two equal elements are one.** `gb_sets` is an ordered *set*: putting `(5, "a")` twice
  keeps one, and `1` and `1.0` are the same element, since it compares with `==`. Day 12 and
  `Retries` lose nothing by that. A program that queues the same job twice on purpose would.
- **Whether the priority is part of the element**, as above and in `gb_sets`, or beside it, as C#
  keeps it.
- **What else it offers**: size, the smallest without taking it, the largest, a walk in order.

**Lean (Claude, 2026-12-12): yes.** The argument is ticket 125's for a set: of the three ways an
author has today, the fast one is written again by every program that needs it, and the one that
reuses OTP loses the element type. Only the compiler can give a collection that keeps its element
type, since a standard row's signature is the compiler's own and a `using` line's return must
pass one guard. A yes decides that B# has one; it does not build it. One part of this lean is a
guess and not a measurement: that programs past the puzzles, a scheduler, a rate limiter, a
timer wheel, will want the earliest of something often enough for the heap to be written again.

**Answered 2026-12-12 (David): Q1 yes.** The lean put to him was yes, and it was in this file
under the question when he answered. His word was *"Yes"*.

- **Q1.** B# has a collection that hands back its smallest element, and the rest.

The answer does not choose what was held, and none of it is asked here. `heap<T>`, `Heap.Put` and
`Heap.?Take` are the placeholder spellings the programs used, not names this ticket decided. What
the alias's body is, is not decided either, so the delta above is still incomplete: a build needs
that answered first, by a ticket. Nothing is built.
[ENG-1249](https://linear.app/davewil/issue/ENG-1249) holds the build, and Day 12 keeps its heap
and its gap row until it lands.

## Not asked here

- **Day 10's map from cost to places.** It serves where every step costs the same, and Day 10
  keeps it whatever the answer here.
- **The refusal's hint.** *"the standard environment has `list<T>`, `option<T>` and
  `result<T, E>`"* leaves out `set<T>` and `map<K, V>`, both built. Seen in passing while
  measuring; it is a defect of the message, not a question.

## Decisions entry

<!-- This ticket's entry. Read whole, here; the map (ENG-165) carries one line. -->

```decisions-entry
- [Is there a collection that hands back its smallest element?](issues/142-is-there-a-priority-queue.md)
  — **yes: B# has a collection that hands back its smallest element, and the rest.** Raised
  2026-12-12 by David after AoC 2026 Day 12 wrote a skew heap of its own for Dijkstra's search,
  where steps cost anything from 0 to millions; resolved the same day in one round of one
  question. An author has three ways today, measured on Day 12: the hand-written heap (fastest,
  written again by every program that needs one), a list kept sorted (nearly as fast on Day 12's
  small grids, each insert walking the list), and OTP's `gb_sets` through `using` (slowest, and
  the set is `term`, so the element type is lost). Not decided, because each exists only under
  this yes and none was asked: what the type is to the checker (OTP's `gb_sets` shape, a recursive
  type the algebra already carries, or a part of its own), its names (`heap<T>`, `Heap.Put` and
  `Heap.?Take` were placeholders), whether two equal elements are one, whether the priority sits
  inside the element or beside it as in C#, and what else it offers. Whatever qualifier holds its
  operations becomes reserved (ticket [96](issues/96-standard-environment-breadth.md) Q6). Not
  built — [ENG-1249](https://linear.app/davewil/issue/ENG-1249), which needs the first of those
  answered by a ticket before any build.
```
