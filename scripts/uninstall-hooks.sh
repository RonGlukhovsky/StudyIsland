#!/bin/bash
# Removes ONLY the StudyIsland entries from ~/.claude/settings.json (backup first).
set -euo pipefail
/usr/bin/python3 - <<'PY'
import json, os, shutil, time

path = os.path.expanduser("~/.claude/settings.json")
if not os.path.exists(path):
    raise SystemExit("No settings.json, nothing to do.")
shutil.copy2(path, path + ".backup-" + time.strftime("%Y%m%d-%H%M%S"))
with open(path) as f:
    data = json.load(f)

hooks = data.get("hooks", {})
for event in list(hooks):
    groups = []
    for g in hooks[event]:
        g["hooks"] = [h for h in g.get("hooks", []) if "study-island/" not in h.get("command", "")]
        if g["hooks"]:
            groups.append(g)
    if groups:
        hooks[event] = groups
    else:
        del hooks[event]
if not hooks:
    data.pop("hooks", None)

# The status line (quota for the island), only if it is ours.
if "StudyIsland/scripts/statusline.sh" in (data.get("statusLine") or {}).get("command", ""):
    data.pop("statusLine")

with open(path, "w") as f:
    json.dump(data, f, indent=2, ensure_ascii=False)
    f.write("\n")
print("StudyIsland hooks and status line removed.")
PY
