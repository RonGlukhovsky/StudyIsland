# StudyIsland 🏝️

**English** · [עברית](README.he.md)

A tiny macOS app that lives around the MacBook notch and keeps a student's day in one place:
Claude Code agents, the next class, upcoming deadlines, a focus timer, and **Noodle**, a little
buddy who reminds you to stand up, drink water and rest your eyes. Built in SwiftUI, no
servers, no accounts, and no AI calls: everything runs locally from your calendar and files.

> The UI is in Hebrew (right-to-left). Sample data in all screenshots.

![The open island](screenshot-island.png)

<!-- GIF placeholder: hovering the notch → the island opens → an agent finishes → green ring -->

## Features

**Claude Code island**
- Every Claude Code session as a row (one row per project), with *working / waiting for you / done*,
  a colored ring on the notch, and a short "peek" when an agent finishes or needs you.
- **Approve from the island**: permission requests show *Allow / Deny* buttons (single request only, never "always").
- **One click restores** the project's windows. Scheduled/headless runs are hidden and never beep.
- Session clocks, plus today's measured Claude Code time and tokens (from local transcripts).
  Quota % appears only if Claude Code's own status line reports it.

**Your study day**
- **Next class** with a countdown, alerts 60 and 15 minutes before, and an automatic **class mode**
  that silences everything during class and tells you what finished when it ends.
- **Deadlines radar** from a Moodle (or any) calendar subscription: the next deadline, expandable list,
  cleaned titles with the course name. Hover a row → **"הגשתי ✓"** (handed in) crosses it out for the day.
  Optional: point `tasksFile` in `~/.study-island/config.json` at your own YAML task list (read-only) and
  items marked `done` disappear, `deferred` ones get a tag.
- **Focus timer** per course (25/50 min), morning **briefing** and evening **"what I did today"** recap.
- **Open course** palette (⌃⌥C): fuzzy Hebrew search → open the folder, the Moodle page,
  the latest file, or start a focus block.
- **File shelf**: drop files on the notch, drag them out later (e.g. into an upload page).
- Floating **daily checklist** (⌃⌥T).

**Noodle 🟡**
- Stand-up, water and 20-20-20 eye reminders, with answers that fit each question.
- Noodle is a **ramen noodle that cooks with your focus time**: every week starts as a dry noodle and,
  with the focus-timer hours of that week (0 / 2 / 6 / 12 / 20 h), becomes cooked, a bowl, a bowl with
  toppings and a full ramen. On Sunday the bowl goes on a shelf and a new week starts. A weak week is just
  a smaller bowl. All of Noodle's lines are in `Sources/NoodleLines.swift`.

| Noodle's cooking stages | Water | Eyes peek & new stage |
|---|---|---|
| ![levels](screenshot-pet.png) | ![water](screenshot-water.png) | ![eyes](screenshot-eyes.png) |

| Morning briefing | Evening recap | Open course (⌃⌥C) |
|---|---|---|
| ![briefing](screenshot-briefing.png) | ![recap](screenshot-recap.png) | ![palette](screenshot-palette.png) |

## Install

Requires macOS 14+ and Xcode ([XcodeGen](https://github.com/yonaskolb/XcodeGen) recommended).

```bash
git clone https://github.com/RonGlukhovsky/StudyIsland.git
cd StudyIsland
./scripts/install.sh     # builds Release, installs to /Applications, starts it
```

- **First run** opens a short setup window: pick your class calendar, deadlines calendar and courses
  folder, and optionally install the Claude Code hooks. Personal settings live in
  `~/.study-island/config.json`, never in the code.
- **Start at login** is on by default (toggle in the ⛱ menu bar icon).
- **No Apple Developer ID**: the app is ad-hoc signed. If a friend gives you a built copy, open it the
  first time with right-click → *Open* (or System Settings → Privacy & Security → *Open Anyway*).
- macOS will ask for **Calendar** access, and optionally **Accessibility** (only for restoring windows).
- Update: `git pull && ./scripts/install.sh`. Development build: `./run.sh`.

### Uninstall
```bash
killall StudyIsland
./scripts/uninstall-hooks.sh      # removes only StudyIsland's hooks + status line (backs up settings.json)
rm -rf /Applications/StudyIsland.app
rm -rf ~/.study-island            # your local data and settings (optional)
```
Turn off the login item first in ⛱, or in System Settings → General → Login Items.

## How it works
- A borderless `NSPanel` over the notch; SwiftUI draws the island, which grows on hover.
- Claude Code hooks (`scripts/hook.sh`) POST each event to a local server on `127.0.0.1:47823`.
- EventKit for classes and deadlines; the Moodle export is read at most every 30 minutes for course names.
- All data stays in `~/.study-island`. See [README.he.md](README.he.md) for the full (Hebrew) docs.

## License
MIT. See [LICENSE](LICENSE).
