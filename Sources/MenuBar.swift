import AppKit
import EventKit

/// The small icon in the menu bar: turn Noodle on/off, mute it, open the checklist, quit.
final class MenuBarController: NSObject, NSMenuDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let noodle: NoodleSettings
    private let calendar: CalendarStore
    private let agents: AgentStore
    private let workspaces: WorkspaceManager
    private let openTodo: () -> Void
    /// "פתח קורס" palette (set by AppDelegate).
    var openPalette: () -> Void = {}

    var dayCards: DayCardsController?

    init(noodle: NoodleSettings, calendar: CalendarStore, agents: AgentStore, workspaces: WorkspaceManager,
         openTodo: @escaping () -> Void) {
        self.workspaces = workspaces
        self.agents = agents
        self.noodle = noodle
        self.calendar = calendar
        self.openTodo = openTodo
        super.init()
        statusItem.button?.image = NSImage(systemSymbolName: "beach.umbrella", accessibilityDescription: "StudyIsland")
        let menu = NSMenu()
        menu.delegate = self          // menuNeedsUpdate rebuilds the items each time it opens
        statusItem.menu = menu
    }

    /// Called right before the menu opens, so checkmarks and text are always current.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        let status = NSMenuItem(title: noodle.statusText, action: nil, keyEquivalent: "")
        status.isEnabled = false
        menu.addItem(status)

        let toggle = item("נודל פעיל", #selector(toggleNoodle))
        toggle.state = noodle.enabled ? .on : .off
        menu.addItem(toggle)
        let eyes = item("תזכורת עיניים (20-20-20)", #selector(toggleEyes))
        eyes.state = WellnessController.eyesEnabled ? .on : .off
        menu.addItem(eyes)
        let water = item("תזכורת מים", #selector(toggleWater))
        water.state = WellnessController.waterEnabled ? .on : .off
        menu.addItem(water)
        let pet = PetStore.shared
        let level = NSMenuItem(title: "נודל \(pet.stageName) · \(pet.hoursText) ריכוז השבוע" + (pet.streak > 0 ? " · 🔥 \(pet.streak)" : ""),
                               action: nil, keyEquivalent: "")
        level.isEnabled = false
        menu.addItem(level)
        // The shelf: last weeks' bowls.
        let shelfItem = NSMenuItem(title: "המדף שלי (\(pet.shelf.count) קערות)", action: nil, keyEquivalent: "")
        let shelfMenu = NSMenu()
        if pet.shelf.isEmpty {
            let none = NSMenuItem(title: "עוד אין קערות. הראשונה תעלה למדף ביום ראשון", action: nil, keyEquivalent: "")
            none.isEnabled = false
            shelfMenu.addItem(none)
        }
        for bowl in pet.shelf.reversed() {
            let hours = String(format: "%.1f", Double(bowl.minutes) / 60)
            let line = NSMenuItem(title: "שבוע \(bowl.weekStart.formatted(.dateTime.day().month())) · \(NoodleLines.stageNames[bowl.stage]) · \(hours) ש׳",
                                  action: nil, keyEquivalent: "")
            line.isEnabled = false
            shelfMenu.addItem(line)
        }
        shelfItem.submenu = shelfMenu
        menu.addItem(shelfItem)
        menu.addItem(item("השתק לשעה", #selector(muteHour)))
        menu.addItem(item("השתק עד מחר", #selector(muteTomorrow)))
        if noodle.isMuted {
            menu.addItem(item("בטל השתקה", #selector(unmute)))
        }

        // Deadlines radar
        menu.addItem(.separator())
        menu.addItem(header("הגשות ב-\(Int(Config.radarDays)) הימים הקרובים"))
        if !calendar.hasAccess {
            menu.addItem(item("אפשר גישה ליומן…", #selector(requestCalendar)))
        } else if calendar.deadlines.isEmpty {
            menu.addItem(header("אין הגשות קרובות 🎉"))
        } else {
            for d in calendar.deadlines.prefix(10) {
                let tag = d.mark == .deferred ? " (נדחה)" : ""
                let line = NSMenuItem(title: "\(d.emoji)  \(d.displayTitle)\(tag) — \(d.whenText)", action: nil, keyEquivalent: "")
                line.isEnabled = false
                menu.addItem(line)
            }
        }
        // Where "already handed in" comes from, and how fresh it is.
        if let source = SubmittedTasks.shared.menuLine {
            menu.addItem(header(source))
        }

        // Work day
        menu.addItem(.separator())
        menu.addItem(header("יום עבודה"))
        let focusItem = NSMenuItem(title: FocusTimer.shared.current == nil ? "עבודה על תרגיל" : "עבודה על תרגיל (פעיל)",
                                   action: nil, keyEquivalent: "")
        focusItem.submenu = FocusMenu.shared.build()
        menu.addItem(focusItem)
        menu.addItem(item("הצג בריפינג בוקר", #selector(showBriefing)))
        menu.addItem(item("מה עשיתי היום", #selector(showRecap)))
        let briefingAuto = item("בריפינג אוטומטי בבוקר", #selector(toggleBriefing))
        briefingAuto.state = DayCardsController.briefingEnabled ? .on : .off
        menu.addItem(briefingAuto)
        let recapAuto = item("סיכום אוטומטי ב-\(Config.recapHour):00", #selector(toggleRecap))
        recapAuto.state = DayCardsController.recapEnabled ? .on : .off
        menu.addItem(recapAuto)

        // Class mode
        menu.addItem(.separator())
        menu.addItem(header("מצב שיעור"))
        let auto = item("מצב שיעור אוטומטי", #selector(toggleClassMode))
        auto.state = calendar.classModeAuto ? .on : .off
        menu.addItem(auto)
        if let current = calendar.classMode {
            menu.addItem(item("כבה מצב שיעור עכשיו (\(current.course))", #selector(endClassNow)))
        }
        let focus = item("הפעל Focus בזמן שיעור (Shortcuts)", #selector(toggleFocus))
        focus.state = FocusShortcuts.enabled ? .on : .off
        menu.addItem(focus)
        menu.addItem(courseFoldersMenu())

        // Which calendars to use
        if calendar.hasAccess {
            menu.addItem(.separator())
            menu.addItem(calendarPicker("יומני שיעורים", selected: Set(calendar.effectiveClassCalendars.map(\.calendarIdentifier)), action: #selector(toggleClassCalendar)))
            menu.addItem(calendarPicker("יומן הגשות", selected: calendar.effectiveDeadlineCalendarIDs, action: #selector(toggleDeadlineCalendar)))
        }

        // Per-project: mute (no sound / auto-open) or hide from the island
        let projects = agents.knownProjects
        if !projects.isEmpty {
            menu.addItem(.separator())
            menu.addItem(projectPicker("השתק פרויקט", selected: agents.mutedProjects, action: #selector(toggleMuteProject)))
            menu.addItem(projectPicker("הסתר פרויקט", selected: agents.hiddenProjects, action: #selector(toggleHideProject)))
            let auto = item("הצג הרצות אוטומטיות", #selector(toggleShowAutomated))
            auto.state = agents.showAutomated ? .on : .off
            menu.addItem(auto)
            // Save the windows that are open right now as this project's workspace.
            let save = NSMenuItem(title: "שמור חלונות לפרויקט", action: nil, keyEquivalent: "")
            let sub = NSMenu()
            for name in projects {
                let count = workspaces.savedCount(for: name)
                let entry = item(count > 0 ? "\(name)  (שמורים \(count))" : name, #selector(saveWindows))
                entry.representedObject = name
                sub.addItem(entry)
            }
            save.submenu = sub
            menu.addItem(save)
        }
        if !workspaces.hasAccessibility {
            menu.addItem(item("אפשר הרשאת נגישות (להחזרת חלונות)…", #selector(askAccessibility)))
        }

        menu.addItem(.separator())
        menu.addItem(item("רשימת היום  \(Config.todoHotKeyLabel)", #selector(showTodo)))
        menu.addItem(item("פתח קורס  \(Config.courseHotKeyLabel)", #selector(showPalette)))
        let login = item("הפעל עם הדלקת המחשב", #selector(toggleLoginItem))
        login.state = LoginItem.isOn ? .on : .off
        menu.addItem(login)
        menu.addItem(.separator())
        menu.addItem(item("יציאה מ-StudyIsland", #selector(quit)))
    }

    private func header(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    /// A submenu listing every calendar, with ✓ next to the chosen ones.
    private func calendarPicker(_ title: String, selected: Set<String>, action: Selector) -> NSMenuItem {
        let parent = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let sub = NSMenu()
        for cal in calendar.calendars {
            let entry = item("\(cal.safeTitle)  (\(cal.source.title))", action)
            entry.representedObject = cal.calendarIdentifier
            entry.state = selected.contains(cal.calendarIdentifier) ? .on : .off
            sub.addItem(entry)
        }
        parent.submenu = sub
        return parent
    }

    /// "מזג קורסים": the same course under two names → one. Saved in courses.json.
    private func mergeMenu(courses: [String]) -> NSMenuItem {
        let parent = NSMenuItem(title: "מזג קורסים", action: nil, keyEquivalent: "")
        let sub = NSMenu()
        // Already merged (automatically or by you): click to undo yours.
        let merged = CourseNames.autoMerged.merging(CourseNames.merges()) { _, mine in mine }
        for (name, into) in merged.sorted(by: { $0.key < $1.key }) {
            let mine = CourseNames.merges()[name] != nil
            let line = item("\(name) ← \(into)\(mine ? "  (לחץ לביטול)" : "  (אוטומטי)")", #selector(unmergeCourse(_:)))
            line.representedObject = name
            line.isEnabled = mine
            sub.addItem(line)
        }
        if !merged.isEmpty { sub.addItem(.separator()) }
        // New merge: course → into another course.
        for name in courses {
            let from = NSMenuItem(title: "\(name) ← לתוך…", action: nil, keyEquivalent: "")
            let targets = NSMenu()
            for target in courses where target != name {
                let t = item(target, #selector(mergeCourse(_:)))
                t.representedObject = [name, target]
                targets.addItem(t)
            }
            from.submenu = targets
            sub.addItem(from)
        }
        parent.submenu = sub
        return parent
    }

    /// "קורסים במודל": each Moodle course number → which course folder.
    private func moodleMenu() -> NSMenuItem {
        let parent = NSMenuItem(title: "קורסים במודל", action: nil, keyEquivalent: "")
        let sub = NSMenu()
        let folders = CourseFolders.candidateFolders().map(\.lastPathComponent).sorted()
        for number in MoodleCourses.allNumbers {
            let current = CourseFolders.moodleFolder(forNumber: number) ?? "?"
            let line = NSMenuItem(title: "\(number) ← \(current)", action: nil, keyEquivalent: "")
            let choices = NSMenu()
            for folder in folders {
                let c = item(folder, #selector(setMoodleCourse(_:)))
                c.representedObject = [number, folder]
                c.state = folder == current ? .on : .off
                choices.addItem(c)
            }
            line.submenu = choices
            sub.addItem(line)
        }
        if MoodleCourses.allNumbers.isEmpty {
            let none = NSMenuItem(title: "עוד לא נקרא יומן מודל", action: nil, keyEquivalent: "")
            none.isEnabled = false
            sub.addItem(none)
        }
        parent.submenu = sub
        return parent
    }

    @objc private func setMoodleCourse(_ sender: NSMenuItem) {
        guard let pair = sender.representedObject as? [String] else { return }
        CourseFolders.setValue(pair[1], forKey: "moodle:" + pair[0])
        calendar.refresh()
    }

    @objc private func mergeCourse(_ sender: NSMenuItem) {
        guard let pair = sender.representedObject as? [String] else { return }
        CourseNames.merge(pair[0], into: pair[1])
        calendar.refresh()
    }
    @objc private func unmergeCourse(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String else { return }
        CourseNames.unmerge(name)
        calendar.refresh()
    }

    private func projectPicker(_ title: String, selected: Set<String>, action: Selector) -> NSMenuItem {
        let parent = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let sub = NSMenu()
        for name in agents.knownProjects {
            let entry = item(name, action)
            entry.representedObject = name
            entry.state = selected.contains(name) ? .on : .off
            sub.addItem(entry)
        }
        parent.submenu = sub
        return parent
    }

    private func item(_ title: String, _ action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    @objc private func toggleEyes() { WellnessController.eyesEnabled.toggle() }
    @objc private func toggleWater() { WellnessController.waterEnabled.toggle() }
    @objc private func toggleNoodle() { noodle.enabled.toggle() }
    @objc private func muteHour() { noodle.muteForOneHour() }
    @objc private func muteTomorrow() { noodle.muteUntilTomorrow() }
    @objc private func unmute() { noodle.unmute() }
    @objc private func showTodo() { openTodo() }
    @objc private func showPalette() { openPalette() }
    @objc private func toggleLoginItem() { LoginItem.set(!LoginItem.isOn) }
    @objc private func toggleShowAutomated() { agents.showAutomated.toggle() }
    @objc private func requestCalendar() { calendar.requestAccess() }
    @objc private func toggleClassCalendar(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        // First click while still on the automatic guess: start from the guess, then flip this one.
        var ids = Set(calendar.effectiveClassCalendars.map(\.calendarIdentifier))
        if ids.contains(id) { ids.remove(id) } else { ids.insert(id) }
        calendar.classCalendarIDs = ids
    }
    @objc private func toggleDeadlineCalendar(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        var ids = calendar.effectiveDeadlineCalendarIDs
        if ids.contains(id) { ids.remove(id) } else { ids.insert(id) }
        calendar.deadlineCalendarIDs = ids
    }
    @objc private func toggleMuteProject(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String else { return }
        if agents.mutedProjects.contains(name) { agents.mutedProjects.remove(name) } else { agents.mutedProjects.insert(name) }
    }
    @objc private func toggleHideProject(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String else { return }
        if agents.hiddenProjects.contains(name) { agents.hiddenProjects.remove(name) } else { agents.hiddenProjects.insert(name) }
    }
    @objc private func saveWindows(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String else { return }
        workspaces.saveVisibleWindows(for: name)
    }
    @objc private func askAccessibility() { workspaces.requestAccessibility() }
    @objc private func showBriefing() { dayCards?.showBriefing() }
    @objc private func showRecap() { dayCards?.showRecap() }
    @objc private func toggleBriefing() { DayCardsController.briefingEnabled.toggle() }
    @objc private func toggleRecap() { DayCardsController.recapEnabled.toggle() }
    @objc private func toggleClassMode() { calendar.classModeAuto.toggle() }
    @objc private func endClassNow() { calendar.dismissedClassID = calendar.classMode?.id }
    @objc private func toggleFocus() { FocusShortcuts.enabled.toggle() }
    @objc private func chooseCourseFolder(_ sender: NSMenuItem) {
        guard let course = sender.representedObject as? String else { return }
        CourseFolders.chooseFolder(for: course)
    }

    /// "תיקיות קורסים": each course from the class calendar → its folder. Click to change.
    private func courseFoldersMenu() -> NSMenuItem {
        let parent = NSMenuItem(title: "תיקיות קורסים", action: nil, keyEquivalent: "")
        let sub = NSMenu()
        let courses = calendar.upcomingCourses
        if courses.isEmpty {
            let none = NSMenuItem(title: "אין שיעורים ביומן בשבועיים הקרובים", action: nil, keyEquivalent: "")
            none.isEnabled = false
            sub.addItem(none)
        }
        for course in courses {
            let folder = CourseFolders.folder(for: course)?.lastPathComponent ?? "בחר תיקייה…"
            let line = item("\(course) ← \(folder)", #selector(chooseCourseFolder(_:)))
            line.representedObject = course
            sub.addItem(line)
        }
        sub.addItem(.separator())
        sub.addItem(mergeMenu(courses: courses))
        sub.addItem(moodleMenu())
        parent.submenu = sub
        return parent
    }

    @objc private func quit() { NSApp.terminate(nil) }
}
