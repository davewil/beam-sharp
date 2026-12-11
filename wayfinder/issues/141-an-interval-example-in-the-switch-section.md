# 141 — Does `switch_inexhaustive` owe a worked example over integer intervals?

Type: spec shape
Status: resolved 2026-12-11 — [ENG-1227](https://linear.app/davewil/issue/ENG-1227)
Raised 2026-12-11 by [round 6 of the clean-room switch audition](../../handoff/audition-switch/evidence/2026-12-11-round6-after-the-spec-grew/NOTES.md).
Blocked by: —

## Why this is raised

A web handler sorts a response status into its family:

```csharp
module Http

public atom Family(int status)
Family(status) -> status switch {
    >= 200 and <= 299 => :success,
    >= 400 and <= 499 => :client_error,
    >= 500 and <= 599 => :server_error
}
```

`bsc` at `59605821` refuses it and names every range it was not given:

```
http.bs:4:26: error: this switch in Family is not exhaustive
  no arm matches:
    <= 199 => ...
    >= 300 and <= 399 => ...
    >= 600 => ...
```

With the four missing families written in (`<= 99` and `>= 600` as `:invalid`, `100`–`199`
as `:informational`, `300`–`399` as `:redirect`) it compiles with no catch-all. The compiler
needs nothing here.

The readers do. Round 6 kept every worker's `switchcheck`, and the five that ran were given both
programs:

| checker | the gap | the full set |
|---|---|---|
| GPT-5.6 Sol | `switch_inexhaustive` | clean |
| Claude Haiku 5.5 | `switch_inexhaustive` | clean |
| Claude Sonnet 5 | `switch_inexhaustive` | clean |
| GPT-5.6 Terra | `switch_inexhaustive` | **`switch_inexhaustive`**, on a correct program |
| GPT-5.6 Luna | **clean**, on a broken program | clean |

Terra reads `>= 5` in an arm but not `>= 200 and <= 299`: it calls any switch holding a span
inexhaustive. Luna treats every relational arm as covering, so it never finds a gap. The held-out
interval cases fail the same way. In round 6 Terra flagged `h01` and `h03`, both exhaustive, and
Luna called `h02`'s gap clean. In round 5 Luna failed all three, reporting `unreachable_arm` on
the two exhaustive ones.

[Round 5's notes](../../handoff/audition-switch/evidence/2026-09-10-round5-midtier-passes/NOTES.md)
set the bar before this round ran: one model failing the interval cluster is a weak reader on one
rule, and *"a second model failing the same cluster would make it one"* — a hole in the
specification. Terra is the second model.

## What §5 shows

§2 states the rule and shows it twice, both at clause heads: three guarded clauses that are
*"exhaustive over `int`, with no catch-all, because the checker carries real integer intervals"*,
and four span clauses, `Classify(>= 4 and <= 7)` and the rest.

§5 says an arm *"takes the clause head's pattern grammar whole, so it may carry a guard, or be a
relational pattern"*, and shows one: `m when m < 5` then `>= 5`, a single cut point. Its worked
example of `switch_inexhaustive` is `Ready(bool b)` missing `false`.

So the packet never shows a span in an arm, and never shows `switch_inexhaustive` reporting a
range. Each is reachable only by carrying §2 across into §5. Three of five readers did. Two
carried half of it each.

This is the shape [ticket 71](71-a-worked-example-narrower-than-its-rule.md) named for
`vacuous_arm`: a worked example narrower than its rule. Its decision was *one worked example per
rule, plus one over a subject the file does not declare*. `Ready` meets that literally: it is over
`bool`, which no file declares. What 71 did not settle is whether coverage over a range is the same
rule as coverage over named cases, or a second one.

## The question

**Does §5 gain the `Http.Family` gap above as a second `switch_inexhaustive` example, beside
`Ready`?**

| | yes | no |
|---|---|---|
| §5 | one more fence after `Ready`, with the message as `bsc` prints it; the arm example keeps its single cut | unchanged |
| compiler | nothing | nothing |
| gates | `check-language.sh` compiles the new fence like every other | — |
| `PACKET.md` | regenerated | — |
| the audition | `h01`–`h03` stop measuring whether a reader carries §2 into §5, and later rounds are not comparable to 5 and 6 on them. Their bounds and module names stay unlike the example | `h01`–`h03` keep measuring the transfer, and a mid-tier reader keeps failing it |
| a reader | sees one span and one gap in the section it is implementing | has to find both in §2 |

A no is a defensible answer: the transfer is what the held-out cases exist to measure, and three
of five readers made it. A yes says that a stranger implementing `switch` should not have to make
it.

## Not asked here

- **Rewording §2.** Both its examples are clause heads, and the audition's checkers analyse
  switches only, so this round says nothing about how §2 reads.
- **The vacuous arm.** `h11` failed in rounds 3 to 5. Ticket 71's fix went into §5 on 2026-09-17,
  and round 6 is the first round after it: four of five lanes got `h11` right. One miss is a
  weak reader, not yet a hole.
- **New held-out cases.** If the answer is yes, whether `h01`–`h03` are replaced by cases the
  packet does not show (a refinement subject, say) is a question for the round that follows.

## The answer — 2026-12-11

**Yes.** David, in one round of the one question above.

§5 of `LANGUAGE.md` now carries `Family(int status)` as a second `switch_inexhaustive`
demonstration, straight after `Ready`, with the message `bsc` prints for it and one sentence
saying that the checker subtracts each span from `int` exactly as it does at a clause head.
`check-language.sh` compiles it, `check-switch-diagnostics.sh` finds it inside a packet
section, and `PACKET.md` is regenerated from it (702 lines to 721). No compiler change.

Rounds after this one are not comparable to rounds 5 and 6 on `h01`–`h03`. Whether those cases
are replaced by ones the packet does not show stays with the next round, as above.

## Decisions entry

```decisions-entry
- [Does `switch_inexhaustive` owe a worked example over integer intervals?](issues/141-an-interval-example-in-the-switch-section.md)
  — **yes: §5 shows `switch_inexhaustive` over `int` ranges as well as over `bool`, with a span
  in an arm and the missing ranges in the message.** The example is a web handler's status
  family, three spans with three gaps, beside `Ready`. It reads ticket
  [71](issues/71-a-worked-example-narrower-than-its-rule.md)'s "one worked example per rule" as
  counting coverage over a range as its own rule: §2 showed spans and gaps only at clause heads,
  and two mid-tier readers in rounds 5 and 6 of the clean-room audition could not carry them
  into a switch arm, one calling a span inexhaustive and one never finding a gap. No compiler
  delta. Raised and resolved 2026-12-11 by David in one round of one question; `PACKET.md`
  regenerated, so later rounds are not comparable on `h01`–`h03`.
```
