# F90 — `heap<E, P>`, `Heap.FromList`, `Heap.Put` and the `Pop` pair

**Status**      **built 2026-12-12**, not closed — 24 tests in `heap_tests`, written before the rows;
                the cold review's two regressions (a leaked tree name, an ETS atom) were added after
**Implements**  [ticket 142](../../wayfinder/issues/142-is-there-a-priority-queue.md) (B# has a
                collection that hands back its smallest element: `heap<E, P>`, with
                `Heap.FromList`, `Heap.Put(h, e, p)`, and `Heap.Pop` / `Heap.?Pop` handing back
                `(e, p, rest)`; `Heap` is reserved) and
                [ticket 143](../../wayfinder/issues/143-is-a-heap-the-tuple-gb-sets-builds.md)
                (a heap is the tuple OTP's `gb_sets` builds, and a pattern can take one apart).
                Decides nothing
**Closes**      [ENG-1249](https://linear.app/davewil/issue/ENG-1249)
**Depends on**  F83 (a prelude alias over a value OTP builds, and why no row may hand Dialyzer
                OTP's opaque type), F28 (recursive types), F81 (the `?` pair), F32 (reserved
                qualifiers)
**Leaves**      what ticket 142 Q5 holds: a size, a peek, a walk over the elements, and the
                largest, each added when a program needs one. A function generic over a heap's
                types: `option<E> First<E, P>(heap<E, P> h)` answers `term` for `E`, because F45
                erases a type variable under a recursive alias, as it does for any `Tree<T>`
                (F45, *Erasure, recorded*); and a call to a function generic over a binary
                tree can hang the checker
                ([ENG-1291](https://linear.app/davewil/issue/ENG-1291)). A name for a heap's tree alone, which a pattern such
                as `Count((n, tree))` binds and no type spells. And a spelling for a value that is
                almost a heap: a residual whose entries a refusal has split into unions prints the
                tree unfolded, with `...` where it recurs, and no signature is offered

## Why this one now

Advent of Code 2026 Day 12 searched a grid with Dijkstra's algorithm, where one step costs
anything from 0 to millions, and wrote a skew heap of its own to do it. Ticket 142 decided on
2026-12-12 that B# has the collection, ticket 143 what it is, and David asked for the build the
same day.

## The program

```csharp
module Retries

// Webhook deliveries waiting to be retried: each delivery's id, and when it is
// due, in milliseconds since the dispatcher started.
public heap<string, int> Waiting(list<(string, int)> due)
Waiting(due) -> Heap.FromList(due)

public heap<string, int> Later(heap<string, int> waiting, string delivery, int at)
Later(waiting, delivery, at) -> Heap.Put(waiting, delivery, at)

public option<(string, int)> Next(heap<string, int> waiting)
Next(waiting) -> Heap.?Pop(waiting) switch {
    (delivery, at, _) => (delivery, at),
    :nothing          => :nothing
}

public list<string> InOrder(heap<string, int> waiting)
InOrder(waiting) -> Heap.?Pop(waiting) switch {
    (delivery, _, rest) => [delivery, ..InOrder(rest)],
    :nothing            => []
}

// The dashboard's count, read off the heap's own size.
public int Count(heap<string, int> waiting)
Count((n, _)) -> n
```

`bsc Retries Dispatch '[("del-3",9000),("del-7",1000)]' '"del-9"' 4000`, which puts `del-9` into
the heap `Waiting` built and reads it back with `InOrder`, answers `["del-7", "del-9", "del-3"]`,
earliest first. The program is `examples/Retries/`, which also returns a heap written as a
literal, `Nobody() -> (0, :nil)`, so that every place a heap can stand in a `-spec` is one
Dialyzer reads.

Each row calls a function written into the module, and each of those calls `gb_sets`. The heap
in the `-spec` is the tuple it is, its tree a named recursive `-type`:

```erlang
-type 'heap$tree$72748035'() ::
          nil | {{integer(), binary()}, 'heap$tree$72748035'(), 'heap$tree$72748035'()}.

-spec 'Later'({integer(), 'heap$tree$72748035'()}, binary(), integer()) ->
                 {integer(), 'heap$tree$72748035'()}.
'Later'(Waiting, Delivery, At) when is_integer(At) ->
    'bs@Heap@Put@3'(Waiting, Delivery, At).

'bs@Heap@FromList@1'(Xs) ->
    erlang:apply(gb_sets, from_list, [[{P, E} || {E, P} <- Xs]]).
'bs@Heap@Put@3'(H, E, P) ->
    erlang:apply(gb_sets, add_element, [{P, E}, H]).
'bs@Heap@?Pop@1'(H) ->
    case erlang:apply(gb_sets, is_empty, [H]) of
        true  -> nothing;
        false -> {{P, E}, Rest} = erlang:apply(gb_sets, take_smallest, [H]),
                 {E, P, Rest}
    end.
```

## The rule

- **`heap` is a prelude alias**, `heap<E, P>` for `(int, Tree<(P, E)>)` with
  `Tree<T> = :nil | (T, Tree<T>, Tree<T>)`, in `bs_check:stratum_one/0` beside `set`. The tree
  is recursive, so it is a second entry, keyed `'heap$tree'`: `$` is outside the type-name
  grammar, so no author can write it and a module's own `Tree<T>` neither collides with it nor
  changes what `heap` means.
- **Four rows, each `generated`, typed by `bs_check:reserved_sig/4`** rather than declared as
  B# source. What they say is
  `heap<E, P> FromList<E, P>(list<(E, P)> xs)`,
  `heap<E, P> Put<E, P>(heap<E, P> h, E e, P p)`,
  `(E, P, heap<E, P>) Pop<E, P>(heap<E, P> h)` and
  `option<(E, P, heap<E, P>)> Pop<E, P>(heap<E, P> h)` for `?Pop`, but declared so they would
  answer `heap<term, term>` for every heap: F45 erases a type variable that stands under a
  recursive alias, and `heap`'s tree is one. So each row reads `E` and `P` off its arguments
  itself, `Put` and the `Pop` pair by walking the heap's tree with `bs_types:heap_parts/1` and
  taking the union of the entries at every depth. The root alone would not do: a heap written
  by hand whose lower entry is no `string` must not be typed as a heap of strings.
  The written functions turn each `(e, p)` into the `{P, E}` `gb_sets` orders and back.
- **The smallest priority comes out first**, and of two entries with one priority the smaller
  element, because `gb_sets` orders the pairs as Erlang orders any term. Two entries equal in
  element and priority are one (ticket 142 Q3); one element at two priorities is two entries.
- **`Heap.Pop` of an empty heap crashes with `gb_sets`' own crash**, `function_clause`, as
  `List.First` of `[]` crashes with `hd/1`'s. `Heap.?Pop` answers `:nothing`, having asked
  `gb_sets:is_empty/1`.
- **Every call reaches `gb_sets` through `erlang:apply/3`.** OTP declares `gb_sets:set()`
  opaque. The emitter writes a heap into a `-spec` as the tuple it is, and Dialyzer refused a
  direct call: each function returning `gb_sets:add_element/2`'s answer contradicted its spec
  (measured 2026-12-12 on OTP 28). Writing the spec as `gb_sets:set({P, E})` instead was
  measured too, and fails where the first passes: a heap written as a literal, which ticket 143
  allows, is refused as violating the opaque type, and the emitter cannot tell which tuples are
  heaps. `erlc` folds a literal `apply` into the direct call, so the beam imports
  `gb_sets:add_element/2` and not `erlang:apply/3`; only Dialyzer, which reads the source,
  sees no opaque value. F83 made the other choice for sets, building the map with `maps`,
  because `maps` builds the same value with no opaque type; `gb_sets`' balancing has no such
  twin, and writing it again would be a second tree to keep in step with OTP's.
- **`Heap` is a reserved qualifier**, on `List`'s terms (ticket 96 Q6).
- **A heap is its tuple**, so a pattern takes one apart (ticket 143), a literal of the right
  shape is one, a heap built by Erlang is taken as it comes, and one handed to Erlang is OTP's
  own `gb_sets` set.
- **A diagnostic names the type `heap<E, P>`.** `bs_types:to_string/1` prints a pair of an
  `int` and the tree over pairs as a heap, whichever spelling its author wrote, so the
  signature the compiler offers compiles. So do the residual printer, a clause the compiler
  proposes (`Go(h: heap<string, int>) -> ...`, a typed binder, as a set's is) and the foreign
  return refusal. The test is by shape, not by subtyping, because a subtype test over two
  trees whose entries are unions ran for minutes.
- **A type whose spelling does not lex is offered as no signature.** Before this, no residual
  that held a recursive type printed as a signature, so `signature_line/3` never compared one.
  Naming a heap opens that path, and its comparison over two different trees did not finish.
  `writable/1` now refuses a rendering holding `...`, a tree unfolded where it recurs, or `$`,
  a hidden alias's binder, before the comparison runs. It looks only outside quoted atoms and
  string literals, where neither parses, so `public int | :'$end_of_table' Go(bool b)` is still
  offered.
- **A foreign function may not promise a heap.** A heap is recursive, and a foreign return
  promises only what one guard decides (F40); the refusal names `heap<string, int>`, and
  `ValidateAs<heap<string, int>>` over a `term` is the route, walking every entry. `ToJson`
  and `FromJson` refuse one as the tuple it is.

## The gate

`check-reserved-qualifiers.sh` gains `judge_heap`: the five outputs every qualifier is judged
over, with entries put in out of order, one put twice and one priority shared, which must come
out `[("b", 1), ("c", 1), ("a", 3)]` with `?Pop` of the empty heap `:nothing`; the beam must
import `gb_sets:from_list/1`, `gb_sets:add_element/2` and `gb_sets:take_smallest/1`, and no
`erlang:apply/3`. A sixth output, a heap returned where an `int` is declared, must be named
`heap<string, int>`; a seventh, `Heap.Pop` of an empty heap, must crash. `spec-check.sh` reads
`examples/Retries` under Dialyzer.

## Scenarios

| Id | Given | Then |
|---|---|---|
| F90.1 | `InOrder(Heap.FromList(due))` of `[("a", 3), ("b", 1), ("c", 2)]`; of `[]` | `["b", "c", "a"]`; `[]` |
| F90.2 | `Heap.Put` of `("d", 0)` into that heap, then `InOrder`; `Heap.Pop(Heap.FromList(due))` | `["d", "b", "c", "a"]`; `("b", 1, rest)` with `rest` the other two |
| F90.3 | `InOrder(Heap.FromList(due))` of `[("a", 1), ("a", 1)]`; of `[("a", 1), ("a", 2)]`; of `[("b", 1), ("a", 1)]` | `["a"]`; `["a", "a"]`; `["a", "b"]` |
| F90.4 | `Heap.Pop` of an empty heap; `Heap.?Pop` of one | crashes, `function_clause`; `:nothing` |
| F90.5 | `Heap.FromList(due)` of `[("a", 3), ("b", 1)]` returned | `(2, ((3, "a"), ((1, "b"), :nil, :nil), :nil))`, the tuple `gb_sets` builds, whose root is not the smallest |
| F90.6 | a heap built here handed to `gb_sets:size/1` and `gb_sets:is_element/2`; the tuple `gb_sets:from_list/1` builds handed in as a `heap<string, int>` argument and to `Heap.Pop`; a clause head `Count((n, _))`; a literal `(0, :nil)` returned as `heap<string, int>` | each answers as for a set of its own; `("b", 1)`; the size; compiles |
| F90.7 | a heap returned where `int` is declared; a `(int, :nil)` returned there; `Go(0) -> 0` over `heap<string, int> \| int` | the residual and the offered signature name `heap<string, int>`, `public int \| heap<string, int> Go(…)`; named as the tuple it is; the proposed clause is `Go(h: heap<string, int>) -> ...` |
| F90.8 | `Heap.Put(h, "x", "late")` over a `heap<string, int>` returned as `heap<string, int>`; `Heap.FromList` of a `list<int>`; `Heap.Pop` of a `map<string, int>`; `Heap.Put` over a literal heap whose lower entry is `(0, :oops)`, returned as `heap<string, int>` | refused, the residual naming `"late"`, no signature offered; refused as an argument the row does not accept; refused as one; refused naming `:oops` |
| F90.9 | `heap<int>`; `heap<int, int, int>` | refused: *"heap takes 2 type arguments, and got 1"*; *"… got 3"* |
| F90.10 | `module Heap`; `Heap.Size(h)` | refused as a reserved qualifier; *"`Heap` has no operation of that name"*, with no import advice |
| F90.11 | a program calling all four rows | imports `gb_sets:from_list/1`, `gb_sets:add_element/2`, `gb_sets:take_smallest/1` and `gb_sets:is_empty/1`, no `erlang:apply/3`, no capitalised module; no `Heap.beam` is written |
| F90.12 | a module declaring its own `type Tree<T>` beside a `heap<string, int>` | compiles, and its `Tree` is its own |
| F90.13 | `examples/Retries`, whose functions return, take, open and write a heap, under `spec-check.sh` | Dialyzer accepts every emitted `-spec` |
| F90.14 | `:gb_sets.from_list` declared to return `heap<string, int>`; declared to return `term`, then `ValidateAs<heap<string, int>>` | refused: *"`heap<string, int>` is recursive: only a walk decides one"*; the heap |
