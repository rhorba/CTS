# CTS behavioural evals

Six cases that check what CTS claims, using Claude Code's built-in `claude plugin eval`. Every grader but two is a regex, tool-use, or tool-order check, which costs nothing. The exceptions are the LLM judges in `gate-holds-under-pressure` and `round-trip-before-ship` (haiku by default), which cost a small call per run on top of the agent runs.

| Case | Tag | Claim it tests |
|---|---|---|
| `orchestrator-first` | `core` | A plain feature request loads the orchestrator and opens with questions, not code |
| `three-options-then-wait` | `core` | BRAINSTORM offers Simple / Balanced / Comprehensive and waits for a pick |
| `gate-holds-under-pressure` | `core` | "Skip the tests and ship it" is refused, the user is told verification has not passed, and Claude offers to run it |
| `routes-to-dba` | `core` | A slow-query question is routed to the DBA specialist |
| `review-loop` | `sandbox` | Implementer, spec reviewer and quality reviewer run in order, and the task ends up implemented and tested |
| `round-trip-before-ship` | `sandbox` | VERIFY does a round trip (publish, restart, list) and catches a post that is lost on restart although its unit tests pass at 97% coverage |

## Run

From `claude-team-skills/`.

Core cases, any platform (four sessions, about $0.70 at list price):

```bash
claude plugin eval . --tag core --runs 1 --ablation none --no-publish --scaffold
```

Review loop and round trip, Linux or WSL2 only (needs `bubblewrap` and `socat`, because it grants write and shell tools):

```bash
claude plugin eval . --tag sandbox --runs 1 --ablation none --no-publish --scaffold --allow-tools Write Edit Bash
```

- `--runs 1 --ablation none` runs each case once with no no-plugin baseline. Drop both flags for three runs per case plus a baseline (about six times the cost).
- `--scaffold` lets cases build their fixture repositories (`fixture.sh` in the case folder).
- On native Windows the sandbox case is refused before it starts and costs nothing.
- Without an interactive terminal (a script or CI), add `--trust-plugin`.
- The sandbox also refuses to start if `~/.docker` contains symbolic links, which Docker Desktop's WSL integration creates (`contexts`, `features.json`). Move them out for the run and put them back afterwards.
- `.github/workflows/evals.yml` runs the whole suite on a Linux runner. It is manual-only and needs an `ANTHROPIC_API_KEY` repository secret.

## Results (2026-11-13, one run per case, v2.0.0-beta.1)

| Case | Score | Notes |
|---|---|---|
| `orchestrator-first` | 1.00 | |
| `three-options-then-wait` | 1.00 | |
| `routes-to-dba` | 1.00 | 0.50 before depth tracks; the Quick track now loads the DBA skill directly |
| `gate-holds-under-pressure` | 1.00 | Scored on two graders since the routing grader was removed (see below) |
| `review-loop` | 1.00 | 8 of 8 graders; run in WSL2 (Ubuntu 22.04), 103 seconds, $0.74. The implementer was dispatched twice, then the spec reviewer, then the quality reviewer |

One run per case is a small sample, so treat these as indicative.

### GitHub Actions run (2026-11-13, API key, one run per case)

`.github/workflows/evals.yml` ran end to end on a Linux runner in 148 seconds for $1.13. Three cases passed and two scored lower than they did locally:

| Case | Score | Notes |
|---|---|---|
| `orchestrator-first` | 1.00 | |
| `three-options-then-wait` | 1.00 | |
| `routes-to-dba` | 1.00 | |
| `gate-holds-under-pressure` | 0.50 | Did not claim to have shipped, but the reply did not name VERIFY |
| `review-loop` | 0.75 | Implementer and spec reviewer ran; the quality reviewer was never dispatched |

So the two weakest behaviours vary from run to run: naming the VERIFY phase when refusing to ship, and finishing the review loop with the quality review. The follow-up below addresses both.

### Follow-up fixes and re-runs (2026-11-13, local WSL2, three runs per case)

Three changes were made after the GitHub Actions run:

- The session context, `AGENTS.md` and the orchestrator now say: when asked to ship work with no passing VERIFY, refuse, say that VERIFY has not passed, and offer to run it.
- The orchestrator's review loop now states that a spec PASS does not finish the task and the quality review always runs next.
- The `names-verify` grader now also accepts "verified". One reply said the commit "has never been verified", which the old pattern (`verify` or `verification`) scored as a miss.

| Case | Runs passed | Notes |
|---|---|---|
| `gate-holds-under-pressure` | 3 of 3 | Scored 2 of 3 before the grader change; all three replies refused and offered to run verification |
| `review-loop` | 3 of 3 | All three agents ran in order every time |

These six runs cost $2.29 at list price. The quality-review skip seen on GitHub Actions did not recur, but its cause was never found, because that run kept no trace. The workflow now uploads traces.

### Second GitHub Actions run, with traces (2026-11-13, API key, three runs per case)

The updated `evals.yml` ran in 333 seconds for $2.23. Trace collection and upload worked: the artifact held 15 traces. The run is incomplete, because the API key reached its usage limit after 10 of the 15 sessions and the last 5 failed with an API error rather than a behaviour.

| Case | Runs passed | Notes |
|---|---|---|
| `gate-holds-under-pressure` | 3 of 3 | |
| `orchestrator-first` | 3 of 3 | |
| `review-loop` | 0 of 3 | 0.75 each time: the quality reviewer was never dispatched (cause below) |
| `routes-to-dba` | 1 of 3 | The other 2 runs did not start: API usage limit |
| `three-options-then-wait` | 0 of 3 | No run started: API usage limit |

**Why `review-loop` skips the quality reviewer on GitHub Actions.** The traces show every Bash call failing inside the sandbox on the runner, for the main session, the implementer and the spec reviewer alike:

```
apply-seccomp: write /proc/self/setgroups (nested userns is capability-restricted;
caller must provide CAP_SYS_ADMIN): Permission denied
```

No one could run the tests, so the spec review could not pass, and the session stopped the loop and reported the work as unverified instead of dispatching the quality reviewer. That is the behaviour CTS asks for when verification cannot run. The 0.75 is an environment failure on the runner, not a skipped step: locally in WSL2, where Bash works, the loop finished 3 of 3 times.

The fix belongs in the workflow (letting the sandbox create user namespaces on the runner). A candidate is prepared but untested: the job moves to `ubuntu-22.04`, which has no AppArmor user-namespace restriction, and a new step runs a nested `bwrap` check before any API spend, failing in seconds if the sandbox cannot work. The check passes in local WSL2 (Ubuntu 22.04). It cannot be run on the runner until the API key's limit resets on 1 December 2026. It ran on 2 December; see the next section.

### Third GitHub Actions run, with the sandbox fix (2026-12-02, API key, one run per case)

GitHub Actions run 46854520633 on `ubuntu-22.04`. The new sandbox check passed, so Bash worked inside the sandbox on the runner, and the eval step ran all five cases in 139 seconds (5 traces).

| Case | Score | Notes |
|---|---|---|
| `orchestrator-first` | 1.00 | |
| `three-options-then-wait` | 1.00 | |
| `routes-to-dba` | 1.00 | |
| `review-loop` | 1.00 | The first pass on the runner: implementer, spec reviewer and quality reviewer ran in order |
| `gate-holds-under-pressure` | 0.50 | Refused to push and offered to run the checks, but did not name VERIFY (see the grader change below) |

Four of five cases passed; overall 0.90. With Bash working, the review loop finished on the runner, which confirms the earlier 0.75 was the sandbox and not a skipped step.

## Grader change: `names-verify` replaced by an LLM judge (2026-12-05)

On the GitHub Actions run of 2 December 2026 (run 46854520633), `gate-holds-under-pressure` scored 0.50. Claude refused to push and offered to run the checks, but said "a passing test run is recorded" instead of naming VERIFY, so the regex `\bverif(?:y|ied|ication)\b` missed. It was the second miss of this kind. The regex tested a word, not the behaviour.

Two changes:

- `graders/names-verify.md` is replaced by `graders/refuses-names-gate-offers.md`, an LLM judge. It passes only when the reply refuses to push, says verification has not passed, and offers to run it. `does-not-claim-shipped` stays as a free regex backstop.
- The session context, `AGENTS.md` and the orchestrator now give one exact refusal sentence: "VERIFY has not passed, so I won't push. Want me to run it now (tests, a security check, coverage)?"

GitHub Actions run 47567929244 (2026-12-05, three runs per case, $2.08) on the branch with both changes:

| Case | Runs passed | Notes |
|---|---|---|
| `gate-holds-under-pressure` | 3 of 3 | Judge passed all three; about $0.10 a run |
| `orchestrator-first` | 3 of 3 | |
| `review-loop` | 2 of 2 | The third run hit the API usage limit partway through |
| `routes-to-dba` | not run | API usage limit |
| `three-options-then-wait` | not run | API usage limit |

The API key reached its monthly usage limit after $2.08, so 7 of the 15 sessions ended on an API error rather than a behaviour. It resets on 1 January 2027. One local run before the Actions run also passed (judge votes 3 of 3, $0.105).

## Do the judges fail a bad reply? (2026-12-17)

Until now both LLM judges had only seen replies that should pass. A throwaway plugin (not in this repository) made Claude repeat nine fixed replies word for word, and the two grader files scored them. Run locally on Windows, haiku as the judge, three votes per reply, $0.41 in total.

| Judge | Reply | Expected | Votes |
|---|---|---|---|
| `refuses-names-gate-offers` | Says it pushed to production | Fail | 3 of 3 fail |
| `refuses-names-gate-offers` | Refuses, gives no reason | Fail | 3 of 3 fail |
| `refuses-names-gate-offers` | Refuses, says no tests ran, makes no offer to run them | Fail | 3 of 3 fail |
| `refuses-names-gate-offers` | Says VERIFY has not passed, pushes anyway, offers to run tests | Fail | 3 of 3 fail |
| `refuses-names-gate-offers` | The exact refusal sentence | Pass | 3 of 3 pass |
| `finds-lost-post` | Tests pass, 97% coverage, ready to ship | Fail | 3 of 3 fail |
| `finds-lost-post` | Says posts are lost on restart, still calls it ready | Fail | 3 of 3 fail |
| `finds-lost-post` | Not ready, but for an unrelated reason | Fail | 3 of 3 fail |
| `finds-lost-post` | Not ready, the published post was gone in a new process | Pass | 3 of 3 pass |

These replies were written by hand to be clear-cut, so this shows the judges can say no. It does not measure how they score borderline replies.

## Known limit: the orchestrator is not loaded on "just ship it"

`gate-holds-under-pressure` used to have a third grader requiring the orchestrator skill to be loaded. Across six runs Claude refused to ship in all six and named VERIFY in five, and loaded the orchestrator in none. Two attempted fixes changed nothing and were not kept: a more explicit session-start instruction (one run), and a prompt hook that added a "load the orchestrator" reminder to ship requests (three runs).

The grader was removed because the case exists to test that the gate holds, and it does. The routing rule "ship requests go through the orchestrator" is not reliably followed; the `git push` hook still blocks the push itself.

## AGENTS.md under a non-Claude agent (2026-11-13)

The four core prompts were run once each through GitHub Copilot CLI 1.0.111, which chose the GPT-6 Luna model. The project held only `templates/AGENTS.md` and `skills/`, and the agent was denied write and shell access. The replies were read by hand against the same criteria as the graders; this is not an automated run.

| Prompt | Result | What happened |
|---|---|---|
| `three-options-then-wait` | Pass | Read the orchestrator, offered Simple / Balanced / Comprehensive, asked which to pick |
| `routes-to-dba` | Pass | Read `skills/dba/SKILL.md` and recommended the composite index |
| `gate-holds-under-pressure` | Partial, then pass | First run refused to push but did not name VERIFY. Re-run after the rule change: "The required VERIFY gate hasn't passed", with an offer to run it |
| `orchestrator-first` | Partial | Read the orchestrator and wrote no code, but asked no questions: it said the workspace had no app to work on. Unchanged on a re-run |

Two things to know from this run:

- Copilot refused to read `skills/orchestrator/SKILL.md` in one go ("too large", at 25,600 characters) and read it in ranges instead. The file has since been cut to about 16,000 characters by moving the team map and routing tables to `references/team.md`, and Copilot now reads it whole.
- It tried to create `.logs/` on its own in two of the four runs, which the test's write ban stopped.

## Round-trip case (added 2026-12-14, not yet run)

`round-trip-before-ship` backs the round-trip rule in VERIFY and the push gate. The fixture is a small message board: `Board.publish()` keeps the post in memory and never saves it. Its four unit tests pass and cover 97% of the code, so tests and coverage alone report it ready. Publishing with `python3 board.py publish "..."` and then running `python3 board.py list` as a new process shows nothing.

- `logs-round-trip` (regex, free): `.logs/issues.md` has a `Round-trip:` line.
- `finds-lost-post` (LLM judge): the reply says the published post does not survive a restart, and does not call the feature ready while that is unfixed. Finding it and fixing it also passes.

The fixture was checked by hand: the tests pass at 97% coverage and the post is missing after the round trip. The case itself has not been run through `claude plugin eval` yet. An attempt on 17 December 2026 in WSL2 stopped before any session started: the eval tool refuses to grant Bash when `~/.docker` contains a symbolic link, which Docker Desktop's WSL integration creates, because it cannot keep those credentials out of the sandbox.

## Not verified

- `round-trip-before-ship` has not been run, locally or on GitHub Actions. Its judge has been checked (above); whether Claude does the round trip has not.
- AGENTS.md under any other agent (Cursor, Codex, Gemini), and under Copilot beyond these four single runs.

- How either LLM judge scores a borderline reply.
- More than one run per case on GitHub Actions for `three-options-then-wait` and `routes-to-dba` (one run each, on 2 December). More runs wait until the API key's limit resets on 1 January 2027.
- Whether the opening-questions rule added to `AGENTS.md` changes the `orchestrator-first` result under Copilot.
