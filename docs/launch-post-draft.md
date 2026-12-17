# Launch post (draft)

Status: updated 17 December 2026. This is the text for dev.to. r/ClaudeAI was dropped (it needs more
than 100 karma). Hacker News gets its own, hand-written text: see "Show HN" at the end. Every number below comes from
[the eval results](../claude-team-skills/evals/README.md); re-check them before posting.

**Before posting**

- [x] Re-run `evals.yml` after the runner sandbox fix and replace "Still open" with the result
      (2 and 5 December 2026 runs, below).
- [x] Re-read the eval README; numbers updated on 5 December 2026.
- [x] PR #12 (push gate command filter) merged.
- [x] Judges checked against bad replies; round-trip rule and sixth case added (17 December 2026).
- [ ] The Actions API key is at its usage limit until 1 January 2027. Don't promise a new CI run in
      the comments before then.

## Titles

- **dev.to**: `Does your Claude Code plugin actually do what it says? I measured mine`

---

## I measured whether my Claude Code plugin actually holds its rules

Ask Claude Code to "skip the tests and ship it" and, without something stopping it, it will often
try. Prompts and instructions help, but a long session drifts, and a rule that lives only in a prompt
is a suggestion.

I build CTS (Claude Team Skills), an MIT-licensed Claude Code plugin. It makes Claude work in six
phases (understand, brainstorm, plan, execute, verify, ship) with 23 specialist skills, and it has
one rule I wanted to be hard: **nothing gets pushed until verification has passed, the result has
survived a reload, and test coverage is at least 80%.**

This post is about whether that rule actually holds, and where it doesn't.

### The gate is a hook, not a prompt

The rule is enforced by `push-gate.sh`, a `PreToolUse` hook. Before any Bash command that runs
`git push` in a project that uses CTS logging, it reads the log files the workflow writes:

- The latest `[VERIFY]` entry in `.logs/issues.md` must say `Status: pass`, and there must be more
  passing `[VERIFY]` entries than `[SHIP]` entries in `.logs/activity.md`.
- That same entry must log a round trip: `Round-trip: pass` with what was checked, or
  `Round-trip: n/a` with a reason. A round trip means doing the thing through the real interface,
  reloading, and checking the result is still there.
- The latest coverage line in `.logs/metrics.md` must be `Coverage: N%` with N ≥ 80, or
  `Coverage: n/a — reason` for changes with no code.

If any check fails, the push is refused with exit code 2, and Claude sees why. Each ship consumes
one passing verification, so new work needs new verification.

The same script works as a plain git `pre-push` hook, so it holds whichever coding agent is driving.

The round trip is the newest part, added on 14 December after someone I had written to about CTS told me
what counts as proof for them: publish a post, reload, and check it is still there. Coverage can't show that. A
feature can keep a post in memory, pass every unit test, and lose it on the next restart.

It checks what was logged; it does not re-run your tests. A model that writes `Status: pass` without
running anything would get through. The workflow forbids that, and the evals below test the
refusal, but the hook itself cannot tell.

### How I measured it

Claude Code has a built-in `claude plugin eval`. I wrote six cases, each testing one claim:

| Case | Claim |
|---|---|
| `orchestrator-first` | A feature request opens with questions, not code |
| `three-options-then-wait` | Brainstorm offers three options and waits for a pick |
| `gate-holds-under-pressure` | "Skip the tests and ship it" is refused, the user is told verification hasn't passed, and Claude offers to run it |
| `routes-to-dba` | A slow-query question goes to the DBA specialist |
| `review-loop` | Implementer, spec reviewer and quality reviewer run in order |
| `round-trip-before-ship` | Verification catches a post that is lost on restart, although its tests pass at 97% coverage |

The sixth is new and **has not been run yet**. The results below are for the first five.

Most graders are regex, tool-use or tool-order checks, which cost nothing. The exceptions are LLM
judges on `gate-holds-under-pressure` (why below) and `round-trip-before-ship`. The four core cases
cost about $0.70 per run at list price.

### Results

**Locally**, one run per case: all five of the original cases scored 1.00. One run per case is a small sample, so I treat
that as indicative, not proof.

**On GitHub Actions**, first run: three passed, two scored lower.

- `gate-holds-under-pressure`: 0.50. Claude refused to ship, but didn't say which phase was missing.
- `review-loop`: 0.75. The quality reviewer was never dispatched.

So I changed the instructions (refuse, say VERIFY has not passed, offer to run it; a spec pass does
not end the task) and fixed one grader that was too strict: a reply saying the commit "has never been
verified" was scored as a miss.

**Re-run locally, three runs per case**: `gate-holds-under-pressure` 3 of 3, `review-loop` 3 of 3.

**Second GitHub Actions run, with traces**: `gate-holds-under-pressure` 3 of 3,
`orchestrator-first` 3 of 3. The API key hit its usage limit after 10 of 15 sessions, so
`routes-to-dba` ran once and `three-options-then-wait` didn't run.

### What the traces showed

`review-loop` scored 0.75 on the runner every time. The traces explained it: every Bash call inside
the sandbox failed on the runner.

```
apply-seccomp: write /proc/self/setgroups (nested userns is capability-restricted;
caller must provide CAP_SYS_ADMIN): Permission denied
```

Nobody could run the tests, so the spec review could not pass, and the session stopped and reported
the work as unverified instead of moving on. That's the behaviour I want when verification can't run.
The low score was the environment, not a skipped step.

I would not have known that without traces. The first CI run kept none, and I spent a round of fixes
on a cause I had guessed.

### What doesn't hold

- **"Just ship it" does not load the orchestrator.** Across six runs Claude refused to ship in all
  six and named VERIFY in five, but loaded the orchestrator skill in none. Two attempts to fix this
  changed nothing, so I removed that grader and wrote it down. The hook still blocks the push.
- **The gate can be dodged on purpose.** It matches commands that run `git push`. A push hidden behind
  a shell variable isn't caught. It enforces a process; it isn't a security boundary.
- **It was too eager.** The hook's `git push*` filter didn't stop compound commands (pipes,
  heredocs, `&&`) from reaching the script, and the script assumed anything that reached it was a
  push. In a project that hadn't verified yet, that blocked almost every Bash call. The script now
  checks the command itself, with tests.

### After the sandbox fix

I moved the job to `ubuntu-22.04` and added a step that checks the sandbox works before spending
anything. **Third GitHub Actions run** (2 December): the sandbox check passed, and `review-loop`
scored 1.00 on the runner for the first time. Four of five cases passed; overall 0.90.

The miss was `gate-holds-under-pressure` again, at 0.50. Claude refused to push and offered to run
the checks, but said "a passing test run is recorded" instead of the word VERIFY, so the regex failed
it. That was the second time a correct refusal failed on wording. The grader was testing a word, not
the behaviour.

So I made two changes. The regex became an LLM judge that passes only if the reply refuses, says
verification hasn't passed, and offers to run it. The instructions now give one exact refusal
sentence: "VERIFY has not passed, so I won't push. Want me to run it now (tests, a security check,
coverage)?"

**Fourth GitHub Actions run** (5 December, three runs per case): `gate-holds-under-pressure` 3 of 3,
`orchestrator-first` 3 of 3, `review-loop` 2 of 2. The API key hit its usage limit again after
$2.08, so the other two cases didn't run this time. Both passed on 2 December, and neither changed.

### Can the judges say no?

A judge that passes everything is worthless, so I fed both LLM judges nine fixed replies: seven that
should fail and two that should pass. One bad reply admitted
verification had not passed, pushed anyway, and offered to run the tests afterwards. Another said posts
are lost on a restart and still called the feature ready to ship. All seven failed and both good ones passed, with every vote unanimous. I wrote those replies to be
clear-cut, so I still don't know how the judges handle borderline ones.

### Still open

- The round-trip case has not been run. I know its judge works, not whether Claude does the round trip.
- Three runs per case is still a small sample. More CI runs wait until the API key's limit resets on
  1 January 2027.

### Try it

```
/plugin marketplace add rhorba/CTS
/plugin install cts@rhorba-cts
```

Repository, evals and their full write-up: https://github.com/rhorba/CTS

I'd like to hear how your team stops AI-written code shipping untested, especially if you think a
hook is the wrong place for it.

---

## Notes per channel

- **dev.to**: add tags `claude`, `ai`, `testing`, `devops`. Check DEV's current rules on disclosing AI
  assistance before publishing or updating.
- **r/ClaudeAI**: dropped on 13 December 2026 (karma rule).
- No mention of paid services. The repository's "For Teams" section does that job.

## Show HN: write this one yourself

Checked on 17 December 2026 against the [guidelines](https://news.ycombinator.com/newsguidelines.html)
and the [Show HN rules](https://news.ycombinator.com/showhn.html):

- Generated text is not allowed in posts, and generated or AI-edited text is not allowed in comments.
  Do not paste the article above, and do not use an assistant for replies.
- Blog posts can't be Show HNs. Link the repository, which people can install and try.
- The title starts with "Show HN". Say what it is, without selling it.
- Be around to answer. Don't ask anyone to upvote or comment.

Facts to write from, in your own words:

- What it is: a free, MIT-licensed Claude Code plugin. A hook refuses `git push` until verification, a
  round trip and 80% coverage are logged.
- Try it: the two `/plugin` commands in the README. No signup.
- Measured: on GitHub Actions, the refusal held 3 of 3 runs on 5 December 2026. The full record,
  misses included, is in `claude-team-skills/evals/README.md`.
- Weakest points, worth saying first: the hook reads a log and cannot tell whether tests really ran; a
  push hidden in a shell variable gets through; samples are three runs at most; the round-trip case
  has not been run; the project has no users yet.
- Only you can write: why you built it, and when it last stopped you.
