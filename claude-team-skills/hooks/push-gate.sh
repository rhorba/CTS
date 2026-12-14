#!/bin/sh
# PreToolUse hook for `git push`. Exit 2 blocks the push; stderr is shown to Claude.
#
# The gate applies only to projects that use CTS logging (a .logs/ directory exists).
# It passes when:
#   1. the most recent [VERIFY] entry in .logs/issues.md has "Status: pass", and
#   2. there are more passing [VERIFY] entries than [SHIP] entries in .logs/activity.md
#      (each ship consumes one verification), and
#   3. the latest coverage line in .logs/metrics.md is >= 80%, or is "n/a", and
#   4. that latest [VERIFY] entry has a "Round-trip:" line saying "pass" with what was checked,
#      or "n/a" with a reason. A round trip is: do the thing through the real interface (publish,
#      save, send), reload or restart, and check the result is still there. Coverage shows the
#      code ran; a round trip shows the outcome survived.

project=${CLAUDE_PROJECT_DIR:-.}
logs="$project/.logs"
min_coverage=80

# As a Claude Code PreToolUse hook, stdin is JSON with tool_input.command. The hooks.json
# `if` filter is not a guarantee (compound commands can still reach this script), so gate
# only commands that run `git push`, also `git -C dir push` or a push inside a pipeline.
# As a git pre-push hook, stdin holds ref lines; those are always gated.
input=$(cat)
case "$input" in
  *'"tool_input"'*)
    printf '%s' "$input" |
      grep -Eq 'git([[:space:]]+-[^[:space:]]+([[:space:]]+[^-[:space:]][^[:space:]]*)?)*[[:space:]]+push([[:space:]]|"|;|&|\||\\|$)' ||
      exit 0
    ;;
esac

[ -d "$logs" ] || exit 0

block() {
  echo "CTS push gate: $1" >&2
  echo "Complete the VERIFY phase, log it, then push again. See the cts:orchestrator skill, Phase 5." >&2
  exit 2
}

issues="$logs/issues.md"
[ -f "$issues" ] || block "no .logs/issues.md, so VERIFY has not been logged."

# Prints "<passing VERIFY count> <status of the last VERIFY entry> <its round trip>".
# An entry runs from its "### " heading to the next one. Only entries with a Status line count.
# The round trip is one of: pass, na, fail, missing, pass-empty, na-empty.
verify=$(awk '
  function close_entry() {
    if (in_verify && status != "") {
      last = status
      last_rt = (rt == "") ? "missing" : rt
      if (status == "pass") passes++
    }
    in_verify = 0; status = ""; rt = ""
  }
  /^### / { close_entry(); in_verify = ($0 ~ /\[VERIFY\]/); next }
  in_verify && status == "" && /^- Status:/ {
    status = ($0 ~ /Status:[ \t]*pass/) ? "pass" : "fail"
  }
  in_verify && rt == "" && /^- Round-trip:/ {
    line = $0
    sub(/^- Round-trip:[ \t]*/, "", line)
    if (line ~ /^[Pp][Aa][Ss][Ss]/)      { kind = "pass"; rest = substr(line, 5) }
    else if (line ~ /^[Nn]\/[Aa]/)       { kind = "na";   rest = substr(line, 4) }
    else                                 { kind = "fail"; rest = "" }
    # The evidence or reason must say something: at least three letters or digits.
    gsub(/[^A-Za-z0-9]/, "", rest)
    rt = (kind != "fail" && length(rest) < 3) ? kind "-empty" : kind
  }
  END { close_entry(); print passes + 0, (last == "" ? "none" : last), last_rt }
' "$issues")
set -- $verify
passes=$1
last=$2
round_trip=${3:-missing}

[ "$last" = "none" ] && block "no [VERIFY] entry with a Status line in .logs/issues.md."
[ "$last" = "pass" ] || block "the latest [VERIFY] entry is not 'Status: pass'. Fix the failures and re-verify."

case "$round_trip" in
  pass | na) ;;
  fail) block "the latest [VERIFY] entry logs a failed round trip: the result did not survive a reload. Fix it and re-verify." ;;
  pass-empty) block "'Round-trip: pass' must say what was checked, e.g. 'Round-trip: pass — published a post, restarted the app, the post is listed'." ;;
  na-empty) block "'Round-trip: n/a' must give a reason, e.g. 'Round-trip: n/a — refactor, nothing is saved or published'." ;;
  *) block "the latest [VERIFY] entry has no 'Round-trip:' line. Do the change through the real interface (publish, save, send), reload or restart, check the result is still there, and log 'Round-trip: pass — what you checked', or 'Round-trip: n/a — reason' when nothing is saved or published." ;;
esac

ships=0
if [ -f "$logs/activity.md" ]; then
  ships=$(grep -c '^### .*\[SHIP\]' "$logs/activity.md")
fi
[ "$passes" -gt "$ships" ] || block "the last passing VERIFY was already used by a previous SHIP. Verify the new changes."

metrics="$logs/metrics.md"
line=""
if [ -f "$metrics" ]; then
  line=$(grep -i 'coverage' "$metrics" | tail -n 1)
fi
[ -n "$line" ] || block "no coverage logged in .logs/metrics.md. Log 'Coverage: N%' or 'Coverage: n/a — reason'."

case "$line" in
  *[Nn]/[Aa]*) exit 0 ;;
esac

percent=$(printf '%s\n' "$line" | sed -n 's/.*[Cc]overage[^0-9]*\([0-9][0-9]*\).*/\1/p')
[ -n "$percent" ] || block "could not read a percentage from the latest coverage line: $line"
[ "$percent" -ge "$min_coverage" ] || block "coverage is ${percent}%, below the ${min_coverage}% gate. Add tests and re-run coverage."

exit 0
