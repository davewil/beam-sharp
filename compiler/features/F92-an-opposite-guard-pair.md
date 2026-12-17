# F92 — a guard and its exact opposite cover every case

**Status**      **built 2026-12-17**, not closed — 15 tests in `guard_pair_tests` and one in
                `body_check_tests`; the seven that compile a program were red before the pass, and
                the six first refusals were green before it and stay green after. The two
                refusals the cold review added, F92.15 and F92.16, were red against the first
                cut of the pass. New gate `check-guard-pair.sh`, seen red on the tree before the
                pass, with eight defects in its `--self-test`. Two older tests pinned the reading this replaces and were
                rewritten (see *Findings*)
**Implements**  [ticket 137](../../wayfinder/issues/137-guards-that-cover-every-case.md) Q1
**Closes**      [ENG-1179](https://linear.app/davewil/issue/ENG-1179) **in part**: Q1, built; Q2 and Q3 are open
**Depends on**  ticket 84's rule that a guard credits nothing on its own, which this narrows for
                one shape and otherwise keeps
**Leaves**      switch arms, and an opposite written with its operands swapped. See *Left*

## Why this one now

Three of the 14 exhaustiveness refusals in ticket 131's first agent run were this shape: `Max`,
`Min` and a `ToDigits`. Each agent spent a version discovering that B# wanted the second guard
dropped.

## The program

```csharp
module Ledger

public string Standing(int balance, int limit)
Standing(balance, limit) when balance >= limit -> "over"
Standing(balance, limit) when balance < limit  -> "ok"
```

`Standing(100, 100)` is `"over"` and `Standing(40, 100)` is `"ok"`. Before F92 it was refused:
`Standing is not exhaustive`, with `Standing(n, n2) -> ...` as the missing case.

## The rule

A clause is credited as if it had no guard when an earlier clause of the same function:

- has the same head, written the same way, line numbers aside, so a name in either guard reads
  the same value;
- has a guard that is one comparison, `<`, `<=`, `>`, `>=`, `==` or `!=`, where this clause's
  guard is its opposite (`<` with `>=`, `<=` with `>`, `==` with `!=`);
- compares the same two operands, in the same order, each a name the head binds or a literal;
- if it is an ordering (`<`, `<=`, `>`, `>=`) against an int literal, the name is an `int`.

Every value the head matches either passes the earlier guard, and was taken there, or fails it
and so passes this one. On the BEAM `A >= B` is `not (A < B)` for any two values, and `==` and
`!=` lower to `=:=` and `=/=`, so each pair is a complement over every operand type. An operand
that can fail breaks this: `a % b == 0` and `a % b != 0` both fail when `b` is zero, so only names
and literals are read. An ordering against an int literal is read only where the name is an `int`,
because the emitter puts an `is_integer/1` test on it: over `int | :none` both `n >= 5` and
`n < 5` fail on `:none`.

The credit lands on the **later** clause of the pair and touches only `Certain`, the set the
clause is known to match. `Possible`, which redundancy, the body's domain and the emitter read,
is unchanged. So a clause between the pair is still reached, and a clause after it is reported
unreachable. No emitted code changes.

## The gate

`check-guard-pair.sh` runs eight programs through `bsc`:

| Probe | Program | Must |
|---|---|---|
| P1 | the ledger, `Standing(100, 100)` | print exactly `"over"` |
| P2 | `Grade` with a clause between the pair and one after it, `Grade(0, 5)` | warn clause 4 unreachable, not clause 2, and run to `:absent` |
| P3 | `a < b` / `a == b` / `a > b` | be refused |
| P4 | `a % b == 0` / `a % b != 0` | be refused |
| P5 | `a >= b` / `b > a` | be refused |
| P6 | the ledger's pair as switch arms | be refused |
| P7 | `[x, y, ..r] when x > 0` / `[y, x, ..r] when x <= 0` | be refused |
| P8 | `n >= 5` / `n < 5` over `int \| :none` | be refused |

Its self-test stubs eight defects: the pair still refused; the credit landing on the earlier
clause; every guarded clause credited; any operand read; swapped operands credited; the arms
given the credit; heads compared by what they match, so P7 crashes; and the int-literal ordering
credited over a union, so P8 crashes. P7 and P8 were seen to crash against the first cut.

## Findings

- **Two tests pinned the reading this replaces.** `body_check_tests` held `x > 0` / `x <= 0` over
  a list element, and `float_tests` held `x < 0.0` / `x >= 0.0`, each as refused because a guard
  credits nothing. Both are the decided shape. Each test now keeps the part that is still true,
  that a guard credits nothing on its own, with two guards that leave a gap (`x > 0` / `x < 0`,
  `x < 0.0` / `x > 0.0`); the list case's opposite pair is F92.14.
- **The three-way split over one name and a literal already compiled.** `x < 0` / `x == 0` /
  `x > 0` over an `int` is exhaustive through the checker's integer intervals, and has been since
  ticket 44. Ticket 137's question named it as a case that stays refused; it was never refused.
  The case that is refused is the same split over **two** names, P3.

- **The cold review found two holes in the first cut, each a program that compiled and then
  crashed with `function_clause`.** Heads were first compared by what they match and the names
  they bind, but every element of a list pattern shares one path, so `[x, y, ..r]` and
  `[y, x, ..r]` looked identical (F92.15); heads are now compared as written. And an ordering
  against an int literal gains `is_integer/1` in emission, so over `int | :none` both guards failed
  on `:none` (F92.16); that shape is now credited only where the name is an `int`.

## Left

- **Switch arms.** `b when b >= limit` then `b when b < limit` in a `switch` is still refused:
  arms are classified by a separate walk, and ticket 137 decided clauses. Asked as ticket 137 Q2.
- **Heads that credit nothing on their own.** A pair over a head with a matched name (`== n`) or
  a binary pattern gains nothing: such a head is an upper bound, credited for nothing even with no
  guard, so the pair is credited for what the head alone would be.
- **Swapped operands.** `b > a` after `a >= b` is the same complement, written the other way.
  Asked as ticket 137 Q3.

## Scenarios

| Id | Given | Then |
|---|---|---|
| F92.1 | the ledger at `(120, 100)`, `(100, 100)`, `(40, 100)` | compiles with no diagnostic; `"over"`, `"over"`, `"ok"` |
| F92.2 | `Max` with `a >= b` / `a < b` and `Min` with `a <= b` / `a > b`, each over both orders and equal values | compiles; the larger, the smaller, the shared value |
| F92.3 | ticket 131's `ToDigits` with `n < b` / `n >= b`, of `1204` and `7` | compiles; `[1, 2, 0, 4]`, `[7]` |
| F92.4 | `==` / `!=` over two `string` names | compiles; `:same`, `:differ` |
| F92.5 | a `float` name against `0.5`, `>=` / `<` | compiles; `:pass` at `0.5`, `:fail` at `0.25` |
| F92.6 | `Grade` with `Grade(0, _)` between the pair | compiles with no warning; `Grade(0, 5)` is `:absent` |
| F92.7 | the ledger with a catch-all after the pair | one warning: clause 3 is unreachable |
| F92.8 | `a < b` / `a == b` / `a > b` | `inexhaustive` |
| F92.9 | `a >= b` / `b > a` | `inexhaustive` |
| F92.10 | `a % b == 0` / `a % b != 0` | `inexhaustive` |
| F92.11 | `a >= b and c > 0` / `a < b` | `inexhaustive` |
| F92.12 | heads `Pick(0, b)` / `Pick(a, b)` | `inexhaustive` |
| F92.13 | the ledger's pair as switch arms | `switch_inexhaustive` |
| F92.14 | `x > 0` / `x <= 0` over a list element | compiles with no diagnostic; `:nonpositive` for `[0, 5]`, `:positive` for `[3]` |
| F92.15 | `[x, y, ..r] when x > 0` / `[y, x, ..r] when x <= 0` | `inexhaustive` |
| F92.16 | `n >= 5` / `n < 5` over `int \| :none` | `inexhaustive` |
