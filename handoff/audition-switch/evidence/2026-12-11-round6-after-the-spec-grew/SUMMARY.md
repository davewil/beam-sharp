# 2026-12-11-round6-after-the-spec-grew

Written by `build-run-manifest.py --summaries`. Do not edit: fix the record or
the lane's `RECORD` and run it again.

**Attempt 1 is the clean-room score.** The final score is what the orchestrator
recorded, after any retry. A lane whose `attempts` is 2 was retried with
attempt 1's check output in its prompt. That prompt is quoted in the lane's
`worker.log`, which is where the attempt 1 column is read from. The worker's
own output is in that log as well, so the column is the log's word and not
the orchestrator's: two different quoted scores are shown as conflicting.

| lane | model | attempt 1 | final | attempts | tokens | elapsed | machine record |
|---|---|---|---|---|---|---|---|
| `claude-haiku55` | `claude-haiku-5-5` | 13/13 visible, 12/12 held-out | 13/13 visible, 12/12 held-out, PASS | 1 | not reported | 1614.0s | run.json `tasks[5]` |
| `claude-sonnet5` | `claude-sonnet-5` | 12/13 visible, 9/12 held-out | 13/13 visible, 12/12 held-out, TIMEOUT | 2 | not reported | 2917.9s | run.json `tasks[6]` |
| `codex-luna` | `gpt-5.6-luna` | 13/13 visible, 7/12 held-out | 13/13 visible, 8/12 held-out, FAIL | 2 | 120623 | 569.1s | run.json `tasks[4]` |
| `codex-sol` | `gpt-5.6-sol` | 13/13 visible, 9/12 held-out | 13/13 visible, 12/12 held-out, PASS | 2 | 101744 | 1065.8s | run.json `tasks[2]` |
| `codex-terra` | `gpt-5.6-terra` | 13/13 visible, 10/12 held-out | 13/13 visible, 8/12 held-out, FAIL | 2 | 165044 | 562.7s | run.json `tasks[3]` |
| `copilot-haiku45` | `github-copilot/claude-haiku-4.5` | no deliverable | no deliverable, FAIL | 2 | not reported | 0.3s | run.json `tasks[1]` |
| `copilot-sonnet5` | `github-copilot/claude-sonnet-5` | no deliverable | no deliverable, FAIL | 2 | not reported | 0.3s | run.json `tasks[0]` |
