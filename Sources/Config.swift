import Carbon.HIToolbox

/// All the knobs you might want to change, in one place.
/// Change a number here, run ./run.sh, done.
enum Config {
    // MARK: Noodle (the stand-up buddy)

    /// Minutes of continuous computer use before Noodle shows up.
    static let noodleAfterMinutes: Double = 50
    /// Minutes with no mouse/keyboard that count as a real break (resets the counter).
    static let breakResetMinutes: Double = 5
    /// "עוד 10 דק׳" button: how long to wait before Noodle comes back.
    static let snoozeMinutes: Double = 10
    /// If you ignore Noodle, it slides away by itself after this many seconds.
    static let noodleAutoHideSeconds: Double = 120
    /// "השתק עד מחר" means until this hour tomorrow morning.
    static let tomorrowStartsAtHour = 6

    // MARK: Next class + deadlines radar (phase 3)

    /// Show the small countdown ("35׳") on the collapsed island from this many minutes before class.
    static let countdownFromMinutes = 60
    /// Auto-open the island with a gentle sound this many minutes before class.
    static let classAlertMinutes = [60, 15]
    /// How long the class alert keeps the island open.
    static let classAlertSeconds: Double = 5
    /// How far ahead the deadlines radar looks.
    static let radarDays: Double = 14
    /// Until you pick calendars in the menu, calendars whose names contain these are used.
    static let classCalendarGuesses = ["courses", "cheese", "צ׳יז", "קורסים", "מערכת"]
    static let deadlineCalendarGuesses = ["moodle", "מודל", "הגשות"]
    /// An event whose title contains one of these words counts as a deadline / exam.
    static let deadlineKeywords = ["הגשה", "להגיש", "תרגיל", "מטלה", "מבחן", "בוחן", "deadline", "due", "HW", "exam", "quiz"]

    // MARK: Approve from the island (phase 4)

    /// Seconds to wait for "אשר"/"דחה" before giving up (then Claude Code shows its normal prompt).
    /// scripts/approve.sh has a hard cap of 25s, so keep this below that.
    static let approvalTimeoutSeconds: Double = 20

    // MARK: Noodle cooks (Pet.swift)

    /// Focus hours this week for each stage: dry, cooked, in the bowl, with toppings, full ramen.
    static let cookStageHours: [Double] = [0, 2, 6, 12, 20]
    /// The week (and a new bowl) starts Sunday at this hour.
    static let weekStartHour: Double = 5

    // MARK: Water and eyes (through Noodle)

    /// 20-20-20: every 20 minutes, look 20 feet (~6 m) away for 20 seconds.
    static let eyesEveryMinutes: Double = 20
    static let eyesSeconds: Double = 20
    /// Water reminder every N minutes of use.
    static let waterEveryMinutes: Double = 60

    // MARK: Work day (focus timer, morning briefing, evening recap)

    /// Focus block lengths offered in the menu (minutes).
    static let focusPresets = [25, 50]
    /// Break Noodle suggests after a finished block.
    static let breakAfterFocusMinutes = 5
    /// Morning briefing: the first time you're active after this hour.
    static let briefingFromHour = 5
    /// The briefing card closes by itself after this many seconds.
    static let briefingSeconds: Double = 30
    /// Deadlines in the briefing: the next N days.
    static let briefingDeadlineDays: Double = 3
    /// Evening recap ("מה עשיתי היום") shows at this hour (if you're at the computer).
    static let recapHour = 21

    /// Moodle gives each deadline's course as a number ("01040012.200"). Number → course folder.
    /// Personal, so it lives in ~/.study-island/config.json (see UserConfig), not here.
    /// Change one from the menu: ⛱ → תיקיות קורסים → קורסים במודל (saved in courses.json).
    static var moodleCourseNumbers: [String: String] { UserConfig.shared.moodleCourseNumbers }

    // MARK: Class mode

    /// One sub-folder per course lives here ("פתח חומרי קורס"). Chosen on first run (config.json).
    static var coursesFolder: String { UserConfig.shared.coursesFolder }
    /// How long the "class started" / "class ended" peeks stay.
    static let classPeekSeconds: Double = 8
    /// Optional: Shortcuts to run when class mode starts/ends (e.g. to turn a Focus on/off).
    /// Opt-in from the ⛱ menu; does nothing if the shortcut doesn't exist.
    static let focusOnShortcut = "StudyIsland Focus On"
    static let focusOffShortcut = "StudyIsland Focus Off"

    // MARK: Daily checklist

    /// Global hotkey that opens/closes the checklist: ⌃⌥T (Control + Option + T).
    /// Key codes: see "kVK_ANSI_..." in Carbon (e.g. kVK_ANSI_T, kVK_Space).
    static let todoHotKeyCode = UInt32(kVK_ANSI_T)
    static let todoHotKeyModifiers = UInt32(controlKey | optionKey)
    static let todoHotKeyLabel = "⌃⌥T"
    /// "פתח קורס": the course palette.
    static let courseHotKeyCode = UInt32(kVK_ANSI_C)
    static let courseHotKeyModifiers = UInt32(controlKey | optionKey)
    static let courseHotKeyLabel = "⌃⌥C"

    // MARK: Agent server

    /// Port of the local server the Claude Code hook talks to (must match scripts/hook.sh).
    static let serverPort: UInt16 = 47823
}
