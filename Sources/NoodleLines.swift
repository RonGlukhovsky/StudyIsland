import Foundation

/// Everything Noodle says, in one place. Edit freely: each list gets one line picked at random.
/// (A line can appear twice in a list to come up more often.)
enum NoodleLines {
    static let later = "עוד \(Int(Config.snoozeMinutes)) דק׳"

    /// After ~50 minutes at the computer: stand up / stretch / walk.
    static let move: [NoodlePrompt] = [
        NoodlePrompt(text: "ישבת שעה, אני כבר מתחיל להידבק לקערה. קום!", yes: "קמתי!", no: later),
        NoodlePrompt(text: "אטריות טובות לא יושבות במקום. קום למתוח רגליים", yes: "קמתי!", no: later),
        NoodlePrompt(text: "\(Int(Config.noodleAfterMinutes)) דקות על האש, גם אתה צריך לצאת מהסיר לרגע", yes: "קמתי!", no: later),
        NoodlePrompt(text: "תמתח את הגב, ארוך כמו אטריה טובה", yes: "נמתחתי", no: later),
        NoodlePrompt(text: "סיבוב קטן? גם ראמן צריך לבעבע קצת", yes: "הלכתי", no: "אחר כך"),
        NoodlePrompt(text: "אל תתייבש לי על הכיסא. סיבוב קטן?", yes: "הלכתי", no: later),
    ]

    /// Water (the first one is Ron's, so it comes up most).
    static let water: [NoodlePrompt] = [
        NoodlePrompt(text: "ברו אתה מבושל, קום לשתות מים", yes: "שתיתי", no: "אחר כך", kind: .water),
        NoodlePrompt(text: "ברו אתה מבושל, קום לשתות מים", yes: "שתיתי", no: "אחר כך", kind: .water),
        NoodlePrompt(text: "ברו אתה מבושל, קום לשתות מים", yes: "שתיתי", no: "אחר כך", kind: .water),
        NoodlePrompt(text: "בלי מים אין מרק. כוס אחת?", yes: "שתיתי", no: "אחר כך", kind: .water),
        NoodlePrompt(text: "המרק שלך מתאדה, תמלא קצת", yes: "שתיתי", no: "אחר כך", kind: .water),
    ]

    /// End of a focus block.
    static let breakTime: [NoodlePrompt] = [
        NoodlePrompt(text: "\(Config.focusPresets.last ?? 50) דקות על הגז! \(Config.breakAfterFocusMinutes) דקות הפסקה, שהאטריות ינוחו",
                     yes: "יוצא להפסקה", no: "ממשיך לעבוד", kind: .breakTime),
        NoodlePrompt(text: "הבלוק נגמר. הפסקה של \(Config.breakAfterFocusMinutes) דקות, אחרת אתה נהיה דייסה",
                     yes: "יוצא להפסקה", no: "ממשיך לעבוד", kind: .breakTime),
    ]

    /// Eyes 20-20-20 (the island's silent peek).
    static let eyes = ["תסתכל רחוק 20 שניות, כאילו אתה מחפש את המלצר"]

    /// Morning briefing title and its button.
    static let morning = "בוקר טוב! המים כבר רותחים"
    static let morningButton = "יאללה!"
    /// Evening recap line and its button.
    static let night = "לילה טוב, אני הולך להתקרר במקרר 🌙"
    static let nightButton = "לילה טוב"

    /// A new week = a new bowl.
    static let newWeek = "קערה חדשה, שבוע חדש. מה מבשלים?"
    /// When the noodle reaches a stage (index = stage number).
    static let stageUp = ["", "", "התבשלתי!", "נכנסתי לקערה!", "קיבלתי תוספות, השבוע הזה טעים", "ראמן מלא! איזה שבוע"]
    /// Stage names (menu, shelf).
    static let stageNames = ["", "יבשה", "מבושלת", "בקערה", "עם תוספות", "ראמן מלא"]
}
