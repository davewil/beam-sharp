# 135 — May a switch arm's binary segment be sized by a name bound outside the switch?

Type: grilling
Status: resolved 2026-12-08 — [ENG-1168](https://linear.app/davewil/issue/ENG-1168). Raised
2026-12-08 by the review of the switch-scoping fix (F7.17); decided the same day by David.
Blocked by: —

## Why this is raised

[Ticket 30](30-binaries-as-a-parsing-grammar.md) §1 decided that a segment may be sized by a bound
variable, `<<size:8, payload:size, _>>`. F13 built that for a function head as a field bound
earlier in the same binary, and `segment_size_not_bound` refuses any other size there. A switch arm was never asked, and an arm has
something a head does not: names bound before the switch. So this compiled and ran:

```csharp
public (binary, binary) Take(int len, binary b)
Take(len, b) -> b switch {
    <<body:len, rest>> => (body, rest),
    _ => ("", b)
}
```

`Take(2, "abcd")` is `("ab", "cd")`. Erlang allows it: a `case` pattern may size a segment by a
variable bound before the `case`. The first cut of the switch-scoping fix renamed `len` with the
arm's own names and broke it; the review caught that, and the fix that shipped spares a name the
pattern only reads.

## Q1

**May an arm's segment be sized by a name bound before the switch?**

**A — yes.** David, 2026-12-08: *"Arms allow outer sizes; document it."*

## What this does not change

- **A function head.** It has nothing bound before it. A parameter beside the binary is a sibling,
  `Take(len, <<body:len, rest>>)`, and stays refused, as ticket 30 has it.
- **A sibling inside an arm's pattern**, `(len, <<payload:len, rest>>)`. Erlang refuses it, since a
  size reads a name bound earlier in the same binary or before the `case`, and never a sibling
  position. Today it gets past the checker and reaches the author as erlc's `variable 'Len@a0' is
  unbound`. That is a defect in the message, not an open question, and is filed apart as
  [ENG-1169](https://linear.app/davewil/issue/ENG-1169); since F7.18 it is `segment_size_not_bound`.
- **The unit.** A size read from a name counts bytes, since `binary` carries unit 8, as F13.5 built
  it and the emitter documents. A width written as a number counts bits. LANGUAGE.md said only the
  second until this ticket.

## Decisions entry

<!-- This ticket's entry. Read whole, here; the map (ENG-165) carries one line. -->

```decisions-entry
- [A switch arm sized by an outer name](issues/135-a-switch-arm-sized-by-an-outer-name.md)
  — **A switch arm's binary segment may be sized by a name bound before the switch**, as well as by
  a field earlier in the same binary: `b switch { <<body:len, rest>> => … }` with `len` a
  parameter. A function head keeps ticket 30's rule, since nothing is bound before it, and a
  sibling position in the same pattern sizes nothing at either site. The size counts bytes.
  Decided 2026-12-08 by David from the F7.17 review
  ([ENG-1168](https://linear.app/davewil/issue/ENG-1168)).
```
