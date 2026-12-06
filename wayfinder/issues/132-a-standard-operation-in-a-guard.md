# 132 — May a guard use a standard operation the BEAM allows in a guard?

Type: grilling
Status: resolved 2026-12-06 — [ENG-1152](https://linear.app/davewil/issue/ENG-1152). Raised and
decided 2026-12-06 by David from the agent head-to-head ([ticket 131](131-agents-writing-bsharp-head-to-head.md))
Blocked by: —

## Why this is raised

A guard may call a BEAM guard function written as a foreign call, and may not call a standard
operation, even when that operation compiles to the same guard function.
[F41](../../compiler/features/F41-call-in-guard.md) settled the first half: *"a foreign call to a
BEAM guard BIF stays legal"*. Nothing settled the second half. F41 was about calls to the
programmer's own functions, and refused standard operations along with them.

Two places hit it:

- **The agent head-to-head (ticket 131).** A call in a guard was refused in 6 of the 18 primed B#
  runs, the most common refusal in that arm. In 4 of those runs the call was a standard operation:
  `Set.Has`, `Set.Size`, `Map.Has`, `List.Length`, and once `Map.Get` beside `List.Length`. In
  the other 2 it was the agent's own function, which stays refused whatever the answer here.
- **AoC 2026 Day 3**, whose `Closed` carries the comment *"A `when` takes no function call, so the
  edges go through a filter"*, and whose part two counts in two `List.Fold`s for the same reason.

## Q1

**May a guard, or a comprehension's `when`, use `Set.Has`, `Map.Has`, `Set.Size`, `Map.Size` and
`List.Length`?** Each one compiles to a BEAM guard function, and none of them can fail on a value
of its declared type.

```csharp
module Grid

// How many trees have another tree straight below them.
public int Stacked(list<(int, int)> spots)
Stacked(spots) -> Count(Set.FromList(spots), spots)

private int Count(set<(int, int)> trees, list<(int, int)> spots)
Count(trees, spots) -> List.Sum([Below(trees, s) for s in spots])

private int Below(set<(int, int)> trees, (int, int) spot)
Below(trees, (r, c)) when Set.Has(trees, (r + 1, c)) -> 1
Below(_, _) -> 0
```

**Today** (`bsc` on master, 2026-12-06):

```
grid.bs:11:30: error: Below calls Set.Has in a guard
  a guard asks a question about the values a clause already
  matched; it cannot call a function. Move the call into the
  body and switch on its answer.
```

The comprehension form, `[(r, c) for (r, c) in spots when Set.Has(trees, (r + 1, c))]`, is
refused with the same message.

**Written as the BEAM's own guard function** it compiles, and `Stacked` over
`[(0,0),(1,0),(2,0),(0,3),(5,5),(6,5)]` returns `3`:

```csharp
using :erlang {
    bool is_map_key(term k, term m)
}

Below(trees, (r, c)) when :erlang.is_map_key((r + 1, c), trees) -> 1
```

So under *yes*, the first program compiles as written. Under *no*, it stays refused. The test the
programmer wants is then spelled only as a foreign call, or as `Below` moved into a body that
switches on the answer, which is what the message tells them to do.

### What the compiler gains under yes

- **The check.** In `bs_check:guard_call/1`, an `e_qcall` whose `declared_rows/0` row is one of
  these five is admitted instead of answering `call_in_guard`. Every other qualified call is
  refused as now.
- **The emitter.** In a guard, `Set.Has` and `Map.Has`, whose rows lower to `maps:is_key/2`, emit
  `erlang:is_map_key/2` with the same argument order. `maps:is_key` is not a guard function and
  `erlc` refuses it there. `Set.Size`, `Map.Size` (`erlang:map_size/1`) and `List.Length`
  (`erlang:length/1`) already lower to guard functions.
- **The checker's reading of the guard does not change.** A call in a guard credits nothing toward
  exhaustiveness (ticket 63), so `Below(_, _) -> 0` is still required, and every agent wrote that
  clause anyway.
- **Tests.** `guard_call_tests` gains each operation admitted in a clause guard, a switch-arm guard
  and a comprehension `when`, beside the refusal of a user call that stays. `LANGUAGE.md` §2's
  guard vocabulary names the five.

## Decision

**Q1 answered 2026-12-06 (David): yes.** `Below` compiles as written. A guard, a switch-arm guard
and a comprehension's `when` may use `Set.Has`, `Map.Has`, `Set.Size`, `Map.Size` and
`List.Length`. The build is the compiler change listed under Q1. A call to any other function in
a guard, the programmer's own included, is refused as before.

## Still held

**`Map.Get` in a guard.** It lowers to `maps:get/2`, whose guard counterpart is `erlang:map_get/2`.
A missing key crashes in a body but only fails the clause in a guard, so the same spelling would
behave two ways. It stays refused in a guard until a program needs it there.

## Decisions entry

<!-- This ticket's entry. Read whole, here; the map (ENG-165) carries one line. -->

```decisions-entry
- [A standard operation in a guard](issues/132-a-standard-operation-in-a-guard.md)
  — **A guard, a switch-arm guard and a comprehension's `when` may use `Set.Has`, `Map.Has`,
  `Set.Size`, `Map.Size` and `List.Length`**, the five standard operations that compile to a BEAM
  guard function and cannot fail on a value of their type. In a guard, `Has` emits
  `erlang:is_map_key/2` in place of `maps:is_key/2`. A guard call credits nothing toward
  exhaustiveness, so the fallback clause stays required. Any other call in a guard is refused as
  before (F41). Raised and decided 2026-12-06 by David from the agent head-to-head, where 4 of 18
  primed runs hit this refusal ([ENG-1152](https://linear.app/davewil/issue/ENG-1152)). Still held:
  `Map.Get`, which crashes in a body but only fails a guard.
```
