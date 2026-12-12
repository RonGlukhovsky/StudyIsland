#!/bin/bash
# StudyIsland hook bridge. Claude Code runs this on each hook event:
#     hook.sh <EventName>      (Claude Code's JSON arrives on stdin)
# It forwards the JSON to the StudyIsland app. It must NEVER slow down or break
# Claude Code: 1-second limit, no output, and always exit 0 (also when the app is closed).
EVENT="${1:-Unknown}"

# Automated runs (scheduled tasks in the Claude app, or headless `claude -p`) are shown
# quietly by the app: no sound, no auto-open. Claude Code tells us via its environment.
AUTO=0
if [ "${CLAUDE_CODE_HOST_SCHEDULED_RUN:-}" = "1" ]; then AUTO=1; fi
case "${CLAUDE_CODE_ENTRYPOINT:-}" in sdk*) AUTO=1 ;; esac

# Where the session runs: inside the Claude desktop app, or in a terminal.
SRC=cli
if [ "${CLAUDE_CODE_ENTRYPOINT:-}" = "claude-desktop" ]; then SRC=desktop; fi

curl -s --max-time 1 -X POST \
  -H 'Content-Type: application/json' -H 'Expect:' \
  --data-binary @- "http://127.0.0.1:47823/event/${EVENT}?auto=${AUTO}&src=${SRC}" >/dev/null 2>&1
exit 0
