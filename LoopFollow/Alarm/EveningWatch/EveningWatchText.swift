// LoopFollow
// EveningWatchText.swift

import Foundation

/// The high watch's words (the evening watch, in the code), in their own table (EveningWatch.xcstrings).
enum EveningWatchText {
    static func units(_ units: Double) -> String {
        Localizer.formatToLocalizedString(units, maxFractionDigits: 2)
    }

    static func unitsWithUnit(_ value: Double) -> String {
        "\(units(value)) \(String(localized: "U"))"
    }

    static func mmol(_ value: Double) -> String {
        Localizer.formatToLocalizedString(value, maxFractionDigits: 1, minFractionDigits: 1)
    }

    static func time(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }

    /// Minutes after midnight as "20:30".
    static func clock(_ minutes: Int) -> String {
        String(format: "%02d:%02d", minutes / 60, minutes % 60)
    }

    /// "Høyvakt". It was «Kveldsvakt» until it could watch around the clock.
    static var name: String {
        String(localized: "High Watch", table: "EveningWatch", comment: "Name of the high watch in the alarm list and on its screens")
    }

    /// The names an alarm was saved under before; one still called that is renamed.
    static let formerNames = ["Kveldsvakt", "Evening Watch"]

    /// In front of the name in titles, as in Loop.
    static let symbol = "📈"

    /// "📈 Høyvakt: 0,35 E?"
    static func title(units value: Double) -> String {
        String(format: String(localized: "📈 High watch: %@ U?", table: "EveningWatch", comment: "Title of a high watch suggestion (1: units)"), units(value))
    }

    /// The alarm's title: the open suggestion, or the name.
    static func title(_ open: EveningWatch.Open?) -> String {
        open.map { title(units: $0.units) } ?? symbol + " " + name
    }

    static var staysHint: String {
        String(localized: "Stays until you answer, or until glucose comes down.", table: "EveningWatch", comment: "Under an evening watch suggestion: how long it stays")
    }

    static var review: String {
        String(localized: "Review", table: "EveningWatch", comment: "Button: opens the bolus screen filled in with the evening watch's dose")
    }

    static var notNow: String {
        // Was «Ikke nå», which looked like a second «Avslå» (Julia, 7 December 2026: "hva er
        // forskjell på ikke nå og avslå?"). It only quiets this phone.
        String(localized: "Quiet 30 min", table: "EveningWatch", comment: "Button: quiets the high watch's alarm on this phone for 30 minutes; the suggestion stays")
    }

    static var decline: String {
        String(localized: "Decline", table: "EveningWatch", comment: "Button: declines the evening watch's suggestion, here and in Loop")
    }

    static var reviewHint: String {
        String(localized: "Nothing is sent until you confirm on the bolus screen. «Quiet 30 min» only quiets this phone; «Decline» removes the suggestion here and in Loop.", table: "EveningWatch", comment: "Under the high watch's buttons")
    }

    static var noRemoteHint: String {
        String(localized: "Give it in Loop, or set up remote control to send it from here.", table: "EveningWatch", comment: "Under the evening watch's buttons when remote bolus is not set up")
    }

    /// The notification for an automatic dose: Loop's own words.
    static func doseNotificationTitle(_ note: EveningWatch.DoseNote) -> String {
        note.given
            ? String(format: String(localized: "📈 High watch gave %@ U", table: "EveningWatch", comment: "Notification when the high watch gave a dose by itself (1: units)"), units(note.units))
            : String(format: String(localized: "📈 High watch could not give %@ U", table: "EveningWatch", comment: "Notification when the pump did not take the high watch's dose (1: units)"), units(note.units))
    }

    // MARK: - Settings

    static var explanation: String {
        String(localized: "The high watch runs in Loop on Walter's phone. When glucose keeps rising or stays high and nothing has been given or eaten for a while, it suggests a correction or, in automatic mode in the evening, gives it. You get a notification for its suggestions; the suggestion stays on the main screen until you answer. Its settings are changed in Loop under Settings → High Watch.", table: "EveningWatch", comment: "Explanation at the top of the high watch settings")
    }

    static var plainNotification: String {
        String(localized: "An ordinary notification with the phone's notification sound. It follows silent mode and Focus, and never plays as an alarm.", table: "EveningWatch", comment: "Footer under the evening watch's notification setting")
    }

    static func mode(_ mode: EveningWatch.LoopSettings.Mode?) -> String {
        switch mode {
        case .off?:
            return String(localized: "Off", table: "EveningWatch", comment: "Evening watch mode in Loop")
        case .suggest?:
            return String(localized: "Suggests", table: "EveningWatch", comment: "Evening watch mode in Loop")
        case .automatic?:
            return String(localized: "Gives by itself", table: "EveningWatch", comment: "Evening watch mode in Loop")
        case nil:
            return "–"
        }
    }

    static var notUploaded: String {
        String(localized: "Loop has not sent its high watch settings yet. They come with a Loop build that has the high watch.", table: "EveningWatch", comment: "High watch settings when Loop's are unknown")
    }

    static var declineReachesLoop: String {
        String(localized: "«Decline» here also declines it in Loop, when the Nightscout token may write. Otherwise it is only hidden here.", table: "EveningWatch", comment: "Footer under the evening watch's settings from Loop")
    }

    // MARK: - Log

    static func decision(_ entry: EveningWatch.Log.Entry) -> String {
        let until = entry.until.map(time) ?? ""
        let value = entry.value ?? 0
        switch entry.kind {
        case "noFreshGlucose":
            return String(localized: "No recent glucose", table: "EveningWatch", comment: "Evening watch log")
        case "missingReadings":
            return String(localized: "Readings missing in the last half hour", table: "EveningWatch", comment: "Evening watch log")
        case "jump":
            return String(localized: "Sensor jump", table: "EveningWatch", comment: "Evening watch log: two readings too far apart")
        case "belowLimit":
            return String(localized: "Under the limit", table: "EveningWatch", comment: "Evening watch log")
        case "notRising":
            return String(localized: "Not rising enough", table: "EveningWatch", comment: "Evening watch log")
        case "falling":
            return String(localized: "Falling", table: "EveningWatch", comment: "Evening watch log")
        case "recentLow":
            return String(localized: "Was under 6 in the last hour", table: "EveningWatch", comment: "High watch log")
        case "recentCarbs":
            return String(format: String(localized: "Meal, waits until %@", table: "EveningWatch", comment: "Evening watch log (1: time)"), until)
        case "recentBolus":
            return String(format: String(localized: "Dose given, waits until %@", table: "EveningWatch", comment: "Evening watch log (1: time)"), until)
        case "recentAction":
            return String(format: String(localized: "Waits until %@ after the last one", table: "EveningWatch", comment: "Evening watch log (1: time)"), until)
        case "enoughTonight":
            return String(localized: "Has given what it may for now", table: "EveningWatch", comment: "High watch log: the most per evening, or per six hours around the clock, is reached")
        case "noInsulinOnBoard":
            return String(localized: "Insulin on board unknown", table: "EveningWatch", comment: "Evening watch log")
        case "highIOB":
            return String(format: String(localized: "%@ U on board", table: "EveningWatch", comment: "Evening watch log (1: insulin on board)"), units(value))
        case "forecastLow":
            return String(format: String(localized: "Loop forecasts %@", table: "EveningWatch", comment: "Evening watch log (1: lowest forecast glucose)"), mmol(value))
        case "reducedInsulin":
            return String(localized: "Override with less insulin on", table: "EveningWatch", comment: "Evening watch log")
        case "cannotDose":
            return String(localized: "Closed loop off or pump busy", table: "EveningWatch", comment: "Evening watch log")
        case "tooSmall":
            return String(localized: "Dose under 0.1 U", table: "EveningWatch", comment: "Evening watch log")
        case "suggested":
            return String(format: String(localized: "Suggested %@ U", table: "EveningWatch", comment: "Evening watch log (1: units)"), units(value))
        case "dosed":
            return String(format: String(localized: "Gave %@ U", table: "EveningWatch", comment: "Evening watch log (1: units)"), units(value))
        case "open":
            return String(localized: "Suggestion waiting", table: "EveningWatch", comment: "Evening watch log")
        case "lapsed":
            return String(localized: "Suggestion no longer needed", table: "EveningWatch", comment: "Evening watch log")
        case "stopped":
            return String(format: String(localized: "Automatic turned off after %@", table: "EveningWatch", comment: "Evening watch log (1: lowest glucose)"), mmol(value))
        default:
            return entry.kind
        }
    }

    static func state(_ action: EveningWatch.Log.Action) -> String {
        switch action.state {
        case "open":
            return String(localized: "Waiting", table: "EveningWatch", comment: "State of an evening watch suggestion")
        case "delivering":
            return String(localized: "Giving", table: "EveningWatch", comment: "State of an evening watch dose being delivered")
        case "given":
            return String(format: String(localized: "Given %@ U", table: "EveningWatch", comment: "State of an evening watch dose (1: units given)"), units(action.givenUnits ?? action.units))
        case "declined":
            return String(localized: "Declined", table: "EveningWatch", comment: "State of an evening watch suggestion")
        case "lapsed":
            return String(localized: "No longer needed", table: "EveningWatch", comment: "State of an evening watch suggestion")
        case "failed":
            return String(localized: "Not delivered", table: "EveningWatch", comment: "State of an evening watch dose the pump did not take")
        default:
            return action.state
        }
    }

    /// "Automatisk · 10,8 og stiger" or "Forslag · 12,5, høy".
    static func describe(_ action: EveningWatch.Log.Action) -> String {
        let kind = action.isAutomatic
            ? String(localized: "Automatic", table: "EveningWatch", comment: "An evening watch dose given by itself")
            : String(localized: "Suggestion", table: "EveningWatch", comment: "An evening watch suggestion")
        let glucose = action.glucose.map(mmol) ?? "–"
        let why = action.trigger == "high"
            ? String(format: String(localized: "%@, high", table: "EveningWatch", comment: "Evening watch: glucose high (1: glucose)"), glucose)
            : String(format: String(localized: "%@ and rising", table: "EveningWatch", comment: "Evening watch: glucose rising (1: glucose)"), glucose)
        return "\(kind) · \(why)"
    }
}

extension EveningWatchText {
    static var suggestedByAI: String {
        String(localized: "Suggested by the AI", table: "EveningWatch", comment: "High watch: the suggestion came from the insight's AI")
    }

    static var suggestedByWatch: String {
        String(localized: "Suggested by the high watch", table: "EveningWatch", comment: "High watch: the suggestion came from its own rules")
    }

    /// "Høyvakten gir selv til 02:00 · gitt 0,55 E i kveld", or that nothing has been given yet.
    static func tonightTitle(_ tonight: EveningWatch.Tonight) -> String {
        let until = time(tonight.until)
        guard tonight.units > 0 else {
            return String(format: String(localized: "High watch doses until %@ · nothing given yet", table: "EveningWatch", comment: "Home banner while Loop's high watch doses by itself, before any dose (1: time)"), until)
        }
        return String(format: String(localized: "High watch doses until %1$@ · %2$@ U given", table: "EveningWatch", comment: "Home banner while Loop's high watch doses by itself (1: time)(2: units given tonight)"), until, units(tonight.units))
    }

    /// "21:16 · 0,15 E ved 9,3"
    static func tonightLine(_ action: EveningWatch.Log.Action) -> String {
        var line = "\(time(action.date)) · \(state(action))"
        if let glucose = action.glucose {
            line += " " + String(format: String(localized: "at %@", table: "EveningWatch", comment: "Home banner, a high watch dose: the glucose it was given at (1: mmol/L)"), mmol(glucose))
        }
        return line
    }

    /// Who gave it: Loop on Walter's phone, LoopFollow, or the high watch itself.
    static func givenFrom(_ action: EveningWatch.Log.Action) -> String? {
        switch action.givenFrom {
        case "loopFollow": return String(localized: "Given from LoopFollow", table: "EveningWatch", comment: "High watch: a suggestion given from LoopFollow")
        case "loop": return String(localized: "Given in Loop", table: "EveningWatch", comment: "High watch: a suggestion given on Walter's phone in Loop")
        case "watch": return String(localized: "Given by the high watch", table: "EveningWatch", comment: "High watch: a dose it gave by itself")
        default: return nil
        }
    }
}
