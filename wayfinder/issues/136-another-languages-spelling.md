# 136 — When an agent writes another language's spelling, does B# accept it or name the B# one?

Type: grilling
Status: open — [ENG-1178](https://linear.app/davewil/issue/ENG-1178)
Raised 2026-12-09 from [ticket 131](131-agents-writing-bsharp-head-to-head.md)'s first run, at
David's request. Blocked by: —

## Why this is raised

Ticket 131 had agents write B# for Advent of Code with no B# in their training data. The first
run's 49 refused B# versions included 12 syntax errors. Recompiled on 2026-12-09 with that day's
`bsc`, the body-on-signature form (F87) now accepts two of them, and
[ENG-1164](https://linear.app/davewil/issue/ENG-1164) (a body ending in a bare name reads a
following `(int, int) F(…)` signature as a call) already covers five more. That defect needs no
decision. What is left is spelling another language taught the agent, refused with a message that
does not name the B# form:

```csharp
private int MaxOf(list<int> xs)
MaxOf([x, ..rest]) -> List.Fold(rest, x, (a, b) => switch a >= b { true => a, false => b })
```

`bsc` says `syntax error before: switch`. The agent wrote C#'s statement order, `switch x { … }`;
B# writes C#'s expression order, `(a >= b) switch { … }`. The agent's next attempt was a guess.
Two more of the same kind from the run:

```csharp
Fits(coords, [(id, tx, ty), ..rest], t) -> Offset(coords, pins1(rest, id, tx, ty), t)
list<(int, int, int)> pins1(list<(int, int, int)> rest, int id, int tx, int ty)
```

A lower-case function name, refused as `syntax error before: pins1`. And `!d`, which B#
already answers well: `beam-sharp has no \`!\``, followed by the comparison to write instead
(`>=` for `not <`, and so on).

`!` shows the pattern that works: the parser sees a known foreign spelling and the diagnostic
says what B# writes there, so the agent's next version is right.

## Q1

**Is the rule "refuse a known foreign spelling, and name the B# spelling in the refusal", as `!`
does today, or does B# accept some of them as a second spelling?**

Under *refuse and name*, the compiler gains one parser error production per spelling
(`switch <expr> {` and a lower-case name in a signature, to start), each with a diagnostic in
`bs_diag` that prints the B# form, and nothing in the language changes. Under *accept*, each
accepted spelling is a second way to write the same program, a grammar change measured for yecc
conflicts, and the formatter has to choose one.

Recommendation: refuse and name. Ticket 131's measure is versions to a correct answer, and a
refusal that names the fix costs one version, as `!` showed. A second spelling buys that version
back at the cost of two ways to read every program.
