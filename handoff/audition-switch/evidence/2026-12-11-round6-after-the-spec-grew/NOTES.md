# Round 6, 2026-12-11: the same cases after the packet grew

**Why this round.** Round 5 ran on 2026-09-10. Since then 180 commits touching `compiler/src`
landed and `PACKET.md` (§2, §3 and §5 of `LANGUAGE.md`) grew from 530 lines to 702.
`oracle.sh` was re-run at `2f1d1e80` and no expectation changed, and
`check.sh --self-test` passed. So the round asks whether the longer packet still
transfers, scored against the same 13 visible and 12 held-out cases.

## What it found

**Attempt 1 is the clean-room score** (see `SUMMARY.md`). On that measure:

| lane | attempt 1 held-out | round 5 attempt 1 |
|---|---|---|
| `claude-haiku55` | **12/12, visible 13/13, first try** | not run |
| `codex-sol` | 9/12 | 9/12 |
| `codex-terra` | 10/12 | 11/12 |
| `codex-luna` | 7/12 | 8/12 |
| `claude-sonnet5` | 9/12, visible 12/13 | not run |

- **Haiku 5.5 is the first lane in six rounds to score 25/25 on its first attempt.**
  It is also the smallest model on the panel.
- **The GPT-5.6 lanes are within one case of round 5 on attempt 1.** The longer packet
  did not cost them anything measurable. Terra's retry made its score worse (10 → 8).
- **Sonnet 5 reached 25/25 on its retry but passed the 1800 s deadline**, so Ringer
  records a TIMEOUT. The submission on disk scores 25/25.

## Shared misses: where the packet is weakest

Revealed with `check.sh --reveal` on the final submissions:

| held-out case | terra | luna |
|---|---|---|
| `h01-interval-exhaustive` | false alarm | |
| `h02-interval-gap` | | called clean |
| `h03-span-exhaustive` | false alarm | |
| `h04-matched-name` | | called clean |
| `h05-catchall-over-closed` | extra tag | |
| `h06-tuple-mixed` | | called clean |
| `h08-arg-not-accepted` | missed | |
| `h11-vacuous-arm` | | called clean |

The interval cases (`h01`–`h03`) have now tripped a mid-tier lane in both rounds
that had one, and now two models have failed them, which round 5's notes named as
the mark of a hole in the specification. Ticket 141 asks whether §5 gains an interval
example. `h11-vacuous-arm` failed in rounds 3 to 5; this is the first round since
ticket 71 added a second vacuous-arm example to §5, and four of five lanes passed it.

## What changed about the panel, and why

- **The Copilot lanes never ran.** opencode 2.0.18 dropped `--dir`, so both died in
  0.3 s on "Unrecognized flag". After the engine block was fixed (`--dir` removed,
  `--dangerously-skip-permissions` → `--auto`, `--standalone` added so the worker's
  server runs inside the sandbox), Copilot answered every Claude model with HTTP 404:
  Haiku 4.5, Haiku 5.5, Sonnet 5 and Sonnet 5.5. Copilot's GPT models and OpenRouter
  worked. They are kept here as `no deliverable`, not as model results.
- **The two Claude lanes moved to the `claude` engine** (Claude Code on the Claude
  subscription), and the Haiku lane moved to Haiku 5.5 at David's request. Neither is
  comparable to round 1's Copilot lanes: different harness, and for Haiku a different
  model.
- **Both harnesses load the machine owner's own skills.** The Codex logs here and in
  round 5 show `superpowers` and `org-brain` being read, so that is not a difference
  between the rounds. The Claude logs' session-init lines listed the owner's
  connectors and skills and are replaced with a one-line marker before commit; the
  scores the summary reads are untouched.
- **opencode 2.0's JSON has no total token count**, so `token_regex` matches nothing
  on that engine. No lane in this round was affected.

## Two Ringer runs, one round

`run.json` merges the five-lane run and the two-lane Claude run that followed it.
