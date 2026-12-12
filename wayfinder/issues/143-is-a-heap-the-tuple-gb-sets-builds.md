# 143 — Is a heap the tuple OTP's `gb_sets` builds?

Type: grilling
Status: open — [ENG-1250](https://linear.app/davewil/issue/ENG-1250)
Raised 2026-12-12 by David, to unblock the build of ticket [142](142-is-there-a-priority-queue.md)'s
collection ([ENG-1249](https://linear.app/davewil/issue/ENG-1249)); one round, one question
Blocked by: —

## Why this is raised

Ticket 142 decided that B# has a collection that hands back its smallest element, and the rest.
It held what that collection is to the checker, and said the build waits on the answer. Every
other thing it held (the names, whether equal elements are one, where the priority sits, what
else it offers) reads the same under either answer here, so this one is asked alone. The
collection is spelled `heap<T>` below, as it was there; the name is still held.

**No ticket decides it, and two bear on it.** Searched 2026-12-12: `wayfinder/issues/` for
`gb_sets`, `heap<`, `opaque` and `newtype`. The hits about a collection are tickets 125, 128 and
142; the two below are the ones that constrain the answer.

- [Ticket 09](09-union-representation.md) §5 made naming pure aliasing: *"No newtypes."* A type
  is the set of its values, and two types over the same values are one type. A distinction is
  bought with a tag, a genuinely different set, and not with a name.
- [Ticket 48](48-a-map-type-in-the-prelude.md) shipped `map<K, V>` declarable but not yet
  destructurable, because *"the expensive half of this feature is matchability, not
  existence"*. A map is still told apart from everything else at run time, by `is_map`.

[Ticket 128](128-what-a-set-is.md) answered the same question for `set<T>`, and answered it
yes: a set is another way to write the map OTP's `sets` builds, `map<T, list<none>>`. That map
has no rule its type does not state. Any map from values to `[]` is a set, and a correct one.
`gb_sets` is different. Its value is a size and a balanced tree, `{Size, Tree}` with
`Tree = nil | {Element, Smaller, Bigger}`, and both the size and the order are rules the shape
does not carry.

Measured 2026-12-12 on the compiler trunk has at `7a3ad752`, OTP 28. The first three rows are
Erlang; the rest are B#, with the type written by hand as that shape:

```csharp
type Tree<T> = :nil | (T, Tree<T>, Tree<T>)
type Waiting<T> = (int, Tree<T>)
```

| Written | What happens |
|---|---|
| `gb_sets:from_list` of five retries due at 5000, 1000, 3000, 9000 and 7000 | `{5, {{5000, …}, …}}`: the tree's root is the retry due at 5000, and its smallest is the one due at 1000 |
| `gb_sets:take_smallest({3, {X, nil, nil}})`, a size that is wrong | answers `X` and the rest `{2, nil}`. `is_empty` of that is `false`, and taking again crashes inside `gb_sets` with `function_clause` |
| `gb_sets:smallest({2, {{5, a}, {{9, b}, nil, nil}, nil}})`, a tree out of order | `{9, b}`, and `is_member({9, b}, …)` is `false` for an element it holds |
| the two aliases above | compile: a parametric recursive alias is already carried |
| `ValidateAs<Waiting<Retry>>` of what `gb_sets:from_list/1` returns | compiles, runs, and passes |
| a clause head reading the root, `Next((_, (top, _, _))) -> top` | compiles, and answers the retry due at 5000 where the earliest is due at 1000 |
| `Made() -> (2, ((5000, 41), ((9000, 42), :nil, :nil), :nil))` returned as a `Waiting<Retry>` | compiles. `gb_sets:smallest` of it answers `(9000, 42)` |

So the type OTP's heap has is one an author can already write, and a value of that type need
not be a heap. The checker passes every row above, and `gb_sets` then answers wrong without
crashing, or crashes inside OTP.

## Round 1

One question.

**Q1. Does `Next` compile when `waiting` is a `heap<Retry>`?**

```csharp
module Retries

// A webhook delivery that failed: when it is due, in milliseconds, and its id.
type Retry = (int, string)

// The dashboard's "next retry", read off the top.
public Retry Next(heap<Retry> waiting)
Next((_, (top, _, _))) -> top
Next((_, :nil))        -> raise :nothing_waiting
```

**Under yes, `heap<T>` is another way to write `(int, Tree<T>)`**, the tuple `gb_sets` builds,
as ticket 128 made `set<T>` the map `sets` builds. `Next` compiles, and answers the wrong retry,
as the table shows: the root of a balanced tree is near its middle, not its smallest. What
follows from it:

- A clause head or a switch arm can take a heap apart, and every pattern that does reads a
  layout OTP does not promise. The type is `-opaque` in `gb_sets` itself, so Dialyzer warns any
  Erlang program that does the same.
- A tuple literal of the right shape is a heap, as `Made()` is, whatever its size and order say.
- A heap prints as the tuple it is, at the command line and in the REPL.
- A heap crosses to Erlang and back with nothing converted, and `ValidateAs` checks its shape,
  not its size or order.

Compiler delta under yes:

- `bs_check:stratum_one/0` gains `heap` beside `set`, a parametric alias whose body is the
  recursive tuple above. The two aliases compile today as an author's own, so the algebra needs
  nothing new.
- `bs_types:to_string/1` prints that tuple as `heap<T>`, as ticket 128 had a set's map printed,
  or diagnostics print the expansion.

**Under no, a heap is a part of its own to the checker, and `Next` is refused**: a heap is not a
tuple to any pattern. Its value at run time is still `gb_sets`' own tuple, so `gb_sets` and every
Erlang function that takes one accepts it unchanged. That makes it the first type in B# told apart
from another by its name and not by its values: a newtype, which ticket 09 declined for every
type an author writes, here granted to one the compiler owns. What follows from it:

- Only the operations `Heap` gives can read a heap. No clause head, arm or `Map`-style row can.
- A tuple literal is never a heap, so `Made()` is refused, and the only heaps are the ones
  `gb_sets` built.
- Nothing at run time tells a heap from a pair, so a function over `heap<T> | (int, string)`
  cannot have a clause for each, and is refused as the last row of ticket 128's table refuses
  two maps no head can tell apart.
- A heap still prints as the tuple it is: printing reads the value, not the type.

Compiler delta under no (Claude's reading; nothing decides the part's shape):

- A part in `bs_types` beside lists, maps, functions and the `opaques` that hold `pid`, `port`
  and `reference`, carrying its element type. `opaques` holds names with no argument, so it
  would need one. Either way every function that names all the parts gains a clause: twelve
  in `bs_types.erl` by a grep for the full set of parts, the type that lists them, and union,
  intersection and difference beside them, as each did for functions in F46.
- `part_bif/1` and the discrimination beside it, which today give each opaque its own guard
  (`is_pid`, `is_port`, `is_reference`), answer that a heap has none, so a clause that would
  need one is refused rather than tested.
- `bs_types:to_string/1` prints it as `heap<T>`, and `ValidateAs<heap<T>>` is refused or checks
  shape only, which is a held question either way.
- A tagged wrapper around the tuple would keep ticket 09's rule, a heap then being a different
  set of values with a test of its own, at the price of every Erlang function that takes a
  `gb_sets` set refusing it unwrapped. Which shape a no takes is held, and asked only under no.

**Lean (Claude, 2026-12-12): yes, narrowly.** The precedent points one way. Ticket 09 made a type
its values and named the cost: the compiler *"will not catch passing one where the other is
meant"*. Ticket 128 then made `set<T>` OTP's own value. A no would be the first exception to
09's rule, granted to a compiler-owned type, and the larger build: a part in the algebra and a
discrimination with no guard. The cost of yes is the one 09 accepted, and it is real here: the
natural first pattern on a heap reads the wrong element and is not refused, and a hand-built
tuple is a heap that `gb_sets` answers wrongly about. Ticket 128's yes was free of that cost,
because a set's type holds nothing but sets. This one is not.

## Not asked here

- **The names, equal elements, where the priority sits, and what else it offers.** Ticket 142
  holds them, and each reads the same under either answer.
- **What a `using` line may promise about a heap.** F42 lets a foreign return promise only what
  one guard decides in O(1), and under either answer no guard decides a heap. It is asked when a
  program hands one across.
