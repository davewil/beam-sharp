# F85 — a guard may use `Set.Has`, `Map.Has`, `Set.Size`, `Map.Size` and `List.Length`

**Status**      **built 2026-12-06**, not closed — tests in `guard_row_tests` (seven red before the
                implementation, the two "still refused" controls green; the nested-call cases
                added after the first review, 18 red before their fix; the arity and foreign-BIF cases
                after the second, 10 red before theirs; F85.15 after the third, 3 red; F85.16 after the fourth, 9 red); `check-guard-calls.sh`
                gains P9–P18 and ten self-test defects, red on P9, P10, P11 and P13 before the
                build, on P14 before the nested-call fix, on P15 and P16 before the arity fix, on P17 and P18 before theirs
**Implements**  [ticket 132](../../wayfinder/issues/132-a-standard-operation-in-a-guard.md): a guard, a
                switch-arm guard and a comprehension's `when` may use the five standard operations
                that compile to a BEAM guard function. Decides nothing
**Closes**      [ENG-1153](https://linear.app/davewil/issue/ENG-1153)
**Depends on**  F41 (a call in a guard is refused in B#'s voice), F83 and F84 (`set<T>` and its
                rows), F75 (`Map` and `List` rows)
**Leaves**      `Map.Get` in a guard, which ticket 132 holds: a missing key crashes a body and only
                fails a guard

## Why this one now

The agent head-to-head ([ticket 131](../../wayfinder/issues/131-agents-writing-bsharp-head-to-head.md))
refused a call in a guard in 6 of 18 primed B# runs, 4 of them a standard operation. AoC 2026
Day 3 works round the same refusal with a filter and two folds. The BEAM allows the test: written
as the foreign call `:erlang.is_map_key(p, trees)` it compiled already, and only B#'s own name for
it was refused. David answered ticket 132 yes on 2026-12-06.

## The program

```csharp
module Grid

public int Stacked(list<(int, int)> spots)
Stacked(spots) -> Count(Set.FromList(spots), spots)

private int Count(set<(int, int)> trees, list<(int, int)> spots)
Count(trees, spots) -> List.Sum([Below(trees, s) for s in spots])

private int Below(set<(int, int)> trees, (int, int) spot)
Below(trees, (r, c)) when Set.Has(trees, (r + 1, c)) -> 1
Below(_, _) -> 0
```

`Stacked([(0,0),(1,0),(2,0),(0,3),(5,5),(6,5)])` is `3`. Before this feature: *`Below` calls
`Set.Has` in a guard*.

## What the compiler gained

- **One table of the five.** `bs_check:guard_rows/0` maps each admitted row to the BEAM guard
  function it is in a guard: `Set.Has` and `Map.Has` to `erlang:is_map_key/2`, `Set.Size` and
  `Map.Size` to `erlang:map_size/1`, `List.Length` to `erlang:length/1`. The check and the
  emitter both read it, so the two cannot disagree about what a guard may call.
- **The check.** `guard_call/1` admits an `e_qcall` whose row is in the table. Every other
  qualified call is `call_in_guard` as before, `Map.Get` and `List.Sum` included.
- **An admitted call's arguments are walked.** The guard walk stops at each call it meets, so
  admitting one hid what it was handed: `Set.Has(s, Big(n))` reached `erlc`, and in a
  comprehension's `when` it compiled and ran, `Map.Get` included. An admitted call now hands its
  arguments back to the walk. The foreign guard-BIF branch had the same hole since F41
  (`:erlang.length(Map.Keys(m))`), and takes the same fix.
- **A row is admitted by name, and its typing keeps every error but one.** The second review
  found two faults. `Set.Has(s)` was not a row at arity 1, so it was told to move into the body,
  when the fault is a missing argument; admitted by name, it gets the row's arity error. And an
  undeclared `:erlang.abs(n)` was refused inside `Set.Has` and accepted beside it. `row_error/1`
  keeps every error typing the admitted call finds, as a body would, except an undeclared BEAM
  guard BIF, which a guard has never asked to be declared. (A first cut kept only two error kinds
  and so dropped `sought_never_found`: `Set.Has(s, (n, n))` over `set<int>` answered false
  where a body refuses it. The third review found it; F85.15 and P17 hold it.) An error located at
  a call the guard refuses is dropped there too: `guard_diags/2` reports that call, and
  `Set.Has(s, Big(n, n))` had been told both that `Big` takes one argument and that it cannot be
  called at all (F85.16, P18).
- **The emitter.** In a guard, and in a comprehension's `when` (which shares the `in_guard`
  flag), an admitted row emits the table's guard function in place of the row's OTP function.
  This matters for `Has` only: `maps:is_key/2` is not a guard function and `erlc` refuses it in a
  guard. The other three already lower to guard functions.
- **Typing.** `mixed_guard_diags/3` types a guard but keeps only the numeric refusals, which was
  safe while a guard held no call. An admitted call's errors are now kept too, so `Set.Has` over
  a `list<int>` is refused in the guard. Without this, `is_map_key(1, [..])` would fail the guard
  quietly and the next clause would answer.
- **Exhaustiveness is unchanged.** A guard call credits nothing, so `Below(_, _) -> 0` is still
  required.

## Scenarios

| # | Scenario |
|---|---|
| F85.1 | `Set.Has` in a clause guard compiles, and `Stacked` returns 3 |
| F85.2 | `Set.Has` in a comprehension's `when` compiles and runs |
| F85.3 | `Map.Has` in a switch-arm guard compiles and runs |
| F85.4 | `Set.Size`, `Map.Size` and `List.Length` in clause guards compile and run |
| F85.5 | `Map.Get` in a guard is still `call_in_guard` |
| F85.6 | another standard operation, `List.Sum`, in a guard is still `call_in_guard` |
| F85.7 | `Set.Has` over a `list<int>` in a guard is `arg_not_accepted`, the only error |
| F85.8 | without the fallback clause the function is `inexhaustive`: a guard call credits nothing |
| F85.9 | the CLI compiles and runs ticket 132's program with no `compile:` relay |
| F85.10 | each of the five, and a false `Set.Has`, compiles and runs in a clause guard, a switch-arm guard and a comprehension's `when` |
| F85.11 | a refused call inside an admitted one — a user call, `Map.Get`, `List.Sum`, `Enum.Sum`, `Map.Keys`, and one inside `:erlang.length` — is `call_in_guard` in every position |
| F85.12 | a wrong arity (`Set.Has(s)`, `Set.Size(s, m)`, `List.Length()`) is `unknown_reserved_operation`, never `call_in_guard`, in every position |
| F85.13 | a foreign guard BIF reads the same inside an admitted call as beside it, and the guard runs |
| F85.14 | the wrong argument is `arg_not_accepted` in every position, and an arm whose only case is guarded is `switch_inexhaustive` |
| F85.15 | a lookup that can never succeed (`Set.Has(s, (n, n))` over `set<int>`) is `sought_never_found` in every position |
| F85.16 | a refused call inside an admitted one is reported once, as the guard's refusal, even with a fault of its own (`Big(n, n)`, `Map.Get` over a list, an undeclared `:string.length`) |
