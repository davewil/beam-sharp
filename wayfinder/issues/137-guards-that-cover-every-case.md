# 137 — Are two guards that together cover every integer credited for exhaustiveness?

Type: grilling
Status: open (round 2) — [ENG-1179](https://linear.app/davewil/issue/ENG-1179)
Raised 2026-12-09 from [ticket 131](131-agents-writing-bsharp-head-to-head.md)'s first run, at
David's request. Blocked by: —

## Why this is raised

[Ticket 84](84-dispatching-the-parts-of-a-numeric-union.md) decided that **a pattern is credited
for exhaustiveness and a guard is not**, and LANGUAGE.md says so: *"A guard call credits nothing
toward exhaustiveness, so the clause after it is still required."* That rule was decided for
dispatch over a numeric union's parts. It also reaches the most ordinary code an agent writes.
From ticket 131's first run, refused, and still refused by `bsc` on 2026-12-09:

```csharp
int Max(int a, int b)
Max(a, b) when a >= b -> a
Max(a, b) when a < b  -> b
```

`Max is not exhaustive`. And:

```csharp
list<int> ToDigits(int n, int b, list<int> acc)
ToDigits(n, b, acc) when n < b  -> [n, ..acc]
ToDigits(n, b, acc) when n >= b -> ToDigits(n / b, b, [n % b, ..acc])
```

Three of the first run's 14 exhaustiveness refusals are this shape: `Max`, `Min` and
`ToDigits`. Each guard pair covers every pair of integers, and each agent spent a version finding
that B# wants the second guard dropped or replaced by a catch-all. The fix B# accepts today:

```csharp
Max(a, b) when a >= b -> a
Max(a, b) -> b
```

## Q1

**Is a guard pair `x < y` / `x >= y` (and the other complementary comparisons, `==`/`!=`,
`<=`/`>`) over the same two operands credited as covering every case?**

Under yes, the checker gains a small pass over a function's guards: two clauses whose heads are
identical up to their guards, and whose guards are one comparison and its complement over the
same names, count as one clause with no guard. That is not a type-algebra change. It reads
guards as text, and `bs_types` keeps no negation node (ticket 63 measured that). Anything wider,
such as `x < 0` / `x == 0` / `x > 0`, stays refused. Under no, the rule stands as ticket 84
wrote it, and the refusal's message gains the accepted form above as advice, which costs agents
one version but not a guess.

Shown to David on 2026-12-15 as a ledger function, `Standing(balance, limit)` with the guards
`balance >= limit` and `balance < limit`, which `bsc` refuses today with `Standing is not
exhaustive` and the residual `Standing(n, n2) -> ...`.

**Answered 2026-12-15 (David): yes.**

## Decisions entry

```decisions-entry
- [Are two guards that together cover every case credited for exhaustiveness?](issues/137-guards-that-cover-every-case.md)
  — **yes, for an exactly opposite pair: two clauses whose heads are identical, whose guards are
  one comparison and its opposite (`<` with `>=`, `<=` with `>`, `==` with `!=`) over the same two
  operands, count as one clause with no guard.** The pass reads the guards as text, and is sound
  for any operands because the BEAM's term order is total, except where emission adds a test the
  author did not write: an ordering against an int literal gains `is_integer/1`, so F92 reads that
  shape only where the name is an `int`. Each operand is a name the head binds or
  a literal, since an operand that can fail (`a % b` with `b` zero) fails both guards. `bs_types`
  gains nothing; anything wider, such as `a < b` / `a == b` / `a > b` over two names, stays
  refused under ticket
  [84](issues/84-dispatching-the-parts-of-a-numeric-union.md)'s rule that a guard credits nothing.
  Raised 2026-12-09 from ticket [131](issues/131-agents-writing-bsharp-head-to-head.md)'s first
  run, where 3 of 14 exhaustiveness refusals had this shape; resolved 2026-12-15 by David in one
  round of one question. Built (F92).
```

**Correction, 2026-12-17, found building F92.** Q1 and the answer shown to David named `x < 0` /
`x == 0` / `x > 0` as staying refused. It was never refused: over an `int` name and literals the
checker's integer intervals have made it exhaustive for as long as the checker has read
guards (LANGUAGE.md's `Classify`). The three-way split that is refused is the one over two names,
`a < b` / `a == b` / `a > b`, and the entry above now says so.

## Round 2 — asked 2026-12-17, after F92 was built

F92 builds Q1 for clause heads, with the operands in the same order. Two programs it still refuses
are the same complement, and neither was asked.

### Q2

**Is the same pair credited on switch arms?**

```csharp
public string Standing(int balance, int limit)
Standing(balance, limit) -> balance switch {
    b when b >= limit => "over",
    b when b < limit  => "ok"
}
```

Refused today: `this switch in Standing is not exhaustive`. Under yes, `arms/10` gains the same
check `walk/7` has, over each arm's pattern and guard, and F92's gate moves P6 from the refused
probes to the accepted ones. Under no, nothing changes.

### Q3

**Is the opposite credited when its operands are written the other way round?**

```csharp
public int Max(int a, int b)
Max(a, b) when a >= b -> a
Max(a, b) when b > a  -> b
```

Refused today: `Max is not exhaustive`. `b > a` is `a < b`, so the pair is the same complement.
Under yes, the check also accepts the opposite with its operator mirrored (`>` for `<`, `>=` for
`<=`) and its operands swapped, and F92's gate moves P5. Under no, nothing changes.
