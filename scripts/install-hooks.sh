#!/bin/bash
# Installs ~/.study-island/hook.sh and registers it in ~/.claude/settings.json.
# Makes a dated backup first and only ADDS entries (your other settings/hooks stay as they are).
# Safe to run again: it skips events that are already registered.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"

mkdir -p "$HOME/.study-island"
cp "$HERE/hook.sh" "$HOME/.study-island/hook.sh"
cp "$HERE/approve.sh" "$HOME/.study-island/approve.sh"
chmod +x "$HOME/.study-island/hook.sh" "$HOME/.study-island/approve.sh"

/usr/bin/python3 - <<'PY'
import json, os, shutil, time

path = os.path.expanduser("~/.claude/settings.json")
hook = os.path.expanduser("~/.study-island/hook.sh")
events = ["SessionStart", "UserPromptSubmit", "PostToolUse", "Stop", "Notification", "SessionEnd"]

data = {}
if os.path.exists(path):
    backup = path + ".backup-" + time.strftime("%Y%m%d-%H%M%S")
    shutil.copy2(path, backup)
    print("Backup:", backup)
    with open(path) as f:
        data = json.load(f)

hooks = data.setdefault("hooks", {})

# Approve from the island: PermissionRequest hook (waits up to ~25s for a click).
approve = os.path.expanduser("~/.study-island/approve.sh")
groups = hooks.setdefault("PermissionRequest", [])
if any("study-island/approve.sh" in h.get("command", "") for g in groups for h in g.get("hooks", [])):
    print("Already registered: PermissionRequest")
else:
    groups.append({"hooks": [{"type": "command", "command": f'"{approve}"', "timeout": 30}]})
    print("Registered: PermissionRequest")
for event in events:
    groups = hooks.setdefault(event, [])
    already = any("study-island/hook.sh" in h.get("command", "")
                  for g in groups for h in g.get("hooks", []))
    if already:
        print("Already registered:", event)
        continue
    groups.append({"hooks": [{"type": "command", "command": f'"{hook}" {event}', "timeout": 3}]})
    print("Registered:", event)

os.makedirs(os.path.dirname(path), exist_ok=True)
tmp = path + ".tmp"
with open(tmp, "w") as f:
    json.dump(data, f, indent=2, ensure_ascii=False)
    f.write("\n")
os.replace(tmp, path)
PY
echo "Done. New Claude Code sessions will report to StudyIsland."
