#!/bin/bash
# Claude Code status line → StudyIsland quota display.
# Claude Code hands the status line its official usage numbers (rate_limits: 5-hour and weekly %,
# Pro/Max only, after the first reply). We keep ONLY those numbers, in ~/.study-island/usage-limits.json,
# so the island can show them. Fast (jq), never fails visibly, prints "Opus · 5h 24% · week 41%".
# Installed in ~/.claude/settings.json as "statusLine"; scripts/uninstall-hooks.sh removes it.
OUT="$HOME/.study-island/usage-limits.json"
INPUT=$(cat)
LIMITS=$(printf '%s' "$INPUT" | /usr/bin/jq -c '.rate_limits // empty' 2>/dev/null)
if [ -n "$LIMITS" ] && [ "$LIMITS" != "null" ]; then
  mkdir -p "$HOME/.study-island" 2>/dev/null
  printf '%s' "$LIMITS" > "$OUT.tmp" 2>/dev/null && mv -f "$OUT.tmp" "$OUT" 2>/dev/null
fi
printf '%s' "$INPUT" | /usr/bin/jq -r '
  [ (.model.display_name // "Claude"),
    (.rate_limits.five_hour.used_percentage // empty | "5h \(floor)%"),
    (.rate_limits.seven_day.used_percentage // empty | "week \(floor)%") ] | join(" · ")' 2>/dev/null || echo "Claude"
exit 0
