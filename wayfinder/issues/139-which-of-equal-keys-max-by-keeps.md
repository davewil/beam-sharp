# 139 — Do `Enum.MaxBy` and `Enum.MinBy` keep the first of equal keys, as Elixir's do?

Type: grilling
Status: resolved 2026-12-10 — [ENG-1199](https://linear.app/davewil/issue/ENG-1199)
Raised 2026-12-09 by the cold review of the F89 build, which built the six operations
[ticket 138](138-where-max-min-find-and-at-live.md) put under `Enum`. Blocked by: —

## Why this is raised

Ticket 138's decisions entry says *"`Enum.At` takes Elixir's behaviour by 96 Q2"*, which reads
[ticket 96](96-standard-environment-breadth.md) Q2 as carrying Elixir's behaviour as well as its
names. Q2's own text asks only about names (*"Operations take Elixir's names, PascalCased"*), and
ticket 138 then states `At`'s behaviour outright instead of leaving it to Q2. So whether Q2
already settles which element `MaxBy` or `MinBy` answers when two elements have equal keys can be
argued either way, and this ticket asks rather than lean on one reading. Some answer had to be built, and F89 built Elixir's:
the first. It is recorded there as built and not decided.

## Q1

**Do `Enum.MaxBy` and `Enum.MinBy` keep the first of equal keys, as Elixir's `max_by` and
`min_by` do?**

```csharp
type Order = (int, int)   // id, total

public Order Biggest(list<Order> orders)
Biggest(orders) -> Enum.MaxBy(orders, ((_, total)) => total)
```

Under yes, `Biggest([(1, 900), (2, 900)])` is `(1, 900)`, and nothing changes: the generated
`MaxBy` replaces the best so far only on a strictly greater key. Under no, it is `(2, 900)`, the
comparison in `bs_emit:best_by_text/2` becomes `>=` (and `<=` for `MinBy`) with its comment,
`enum_pairs_tests`'s `first_of_equal_keys_wins_test` is rewritten to the last, and the sentences
saying "the first of equal keys" in F89, its README row, STANDARD-ENVIRONMENT.md's `Enum.At` row,
LANGUAGE.md and the AoC cheat sheet change with it. Under yes, those sentences lose "not yet
decided".

**Answered 2026-12-10 (David): yes, the first wins.**

## Decisions entry

```decisions-entry
- [Do `Enum.MaxBy` and `Enum.MinBy` keep the first of equal keys?](issues/139-which-of-equal-keys-max-by-keeps.md)
  — **yes: of two elements with equal keys, `Enum.MaxBy` and `Enum.MinBy` (and their `?` forms)
  answer the first, as Elixir's `max_by` and `min_by` do.** F89 had built this before it was
  decided, so nothing in the compiler changes; the documents stop calling it open. Raised
  2026-12-09 by F89's cold review, since ticket [96](issues/96-standard-environment-breadth.md)
  Q2 names Elixir's operations without saying their behaviour comes too; resolved 2026-12-10 by
  David in one round of one question. Built (F89).
```
