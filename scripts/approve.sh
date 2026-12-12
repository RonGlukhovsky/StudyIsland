#!/bin/bash
# StudyIsland "approve from the island" bridge — a Claude Code PermissionRequest hook.
# Sends the permission request to the StudyIsland app and waits for "אשר" / "דחה".
#
# Safety rules:
#  * Automated runs (scheduled tasks, headless `claude -p`) are never handled here.
#  * App not running, or no click in time → print nothing, exit 0 → no decision,
#    so Claude Code's normal permission prompt is used.
#  * "allow" covers ONLY this single request: we never send updatedPermissions ("always allow").
#  * curl's --max-time is a hard cap, so this can never block Claude Code for long.
#    (The app itself gives up after Config.approvalTimeoutSeconds = 20s.)
if [ "${CLAUDE_CODE_HOST_SCHEDULED_RUN:-}" = "1" ]; then exit 0; fi
case "${CLAUDE_CODE_ENTRYPOINT:-}" in sdk*) exit 0 ;; esac

ANSWER=$(curl -s --max-time 25 -X POST \
  -H 'Content-Type: application/json' -H 'Expect:' \
  --data-binary @- "http://127.0.0.1:47823/approve" 2>/dev/null)

case "$ANSWER" in
  allow)
    printf '%s\n' '{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"allow"}}}' ;;
  deny)
    printf '%s\n' '{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"deny","message":"The user denied this request from StudyIsland."}}}' ;;
esac
exit 0
