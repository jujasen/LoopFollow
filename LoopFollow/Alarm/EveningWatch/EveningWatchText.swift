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
        String(localized: "The high watch runs in Loop on Walter's phone. When glucose keeps rising or stays high and nothing has been given or eaten for a while, it suggests a correction or, in automatic mode in the evening, gives it. You get a notification for its suggestions; the suggestion stays on the main screen until you answer. Its settings are changed here («Change in Loop» below) or in Loop under Settings → High Watch.", table: "EveningWatch", comment: "Explanation at the top of the high watch settings")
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
        case "aiSaysWait":
            return String(localized: "The AI says wait", table: "EveningWatch", comment: "High watch log: the insight's AI says no correction now")
        case "askingAI":
            return String(format: String(localized: "Would give %@ U, asks the AI first", table: "EveningWatch", comment: "High watch log: it would correct and waits for a fresh assessment from the insight's AI (1: units)"), units(value))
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

    static var suggestedWithoutAI: String {
        String(localized: "The AI did not answer: the high watch's own limits", table: "EveningWatch", comment: "High watch: it follows the AI, but got no assessment and went by its own rules")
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

// MARK: - Changing Loop's settings from here

extension EveningWatchText {
    static var changeInLoop: String {
        String(localized: "Change in Loop", table: "EveningWatch", comment: "High watch: link to the screen that changes Loop's high watch settings from LoopFollow")
    }

    static var updateLoopToChange: String {
        String(localized: "Update Loop to change these from here.", table: "EveningWatch", comment: "High watch: this Loop doesn't take changes to the high watch from LoopFollow")
    }

    static var saveInLoop: String {
        String(localized: "Save in Loop", table: "EveningWatch", comment: "High watch: button that sends the changed settings to Loop")
    }

    static var sent: String {
        String(localized: "Sent. Loop uses it after its next run, within 5 minutes.", table: "EveningWatch", comment: "High watch: the changed settings were sent to Loop")
    }

    static var sendFailed: String {
        String(localized: "Couldn't send it to Loop: Nightscout didn't take it. Try again.", table: "EveningWatch", comment: "High watch: sending the changed settings to Nightscout failed")
    }

    static var cannotWrite: String {
        String(localized: "LoopFollow can only read Nightscout, so it can't send this to Loop. Give LoopFollow a token with the careportal role (Settings → Nightscout).", table: "EveningWatch", comment: "High watch: the changed settings could not be sent, the Nightscout token can't write")
    }

    static var saveFooter: String {
        String(localized: "Nothing changes until you save. Loop checks every value against its own limits and uses the new settings after its next run.", table: "EveningWatch", comment: "High watch: footer under the save button")
    }

    static var modeSuggest: String {
        String(localized: "Suggest", table: "EveningWatch", comment: "High watch mode in the picker: it suggests, a person gives")
    }

    static var modeOffFooter: String {
        String(localized: "When glucose keeps rising or stays high and nothing has been given or eaten for a while, the high watch suggests a correction or gives it. It goes by glucose itself, not by Loop's forecast.", table: "EveningWatch", comment: "High watch settings: explanation when off")
    }

    static var modeSuggestFooter: String {
        String(localized: "Suggests a correction in Loop and in LoopFollow. The suggestion stays until it is given or declined, or until glucose comes down.", table: "EveningWatch", comment: "High watch settings: explanation of suggestion mode")
    }

    static var modeAutomaticFooter: String {
        String(localized: "Gives the correction itself and keeps watching until the window ends. Every dose shows in Loop, in LoopFollow and in Nightscout.", table: "EveningWatch", comment: "High watch settings: explanation of automatic mode")
    }

    static var modeAutomaticAllDayFooter: String {
        String(localized: "Gives the correction itself in the hours below, and suggests it the rest of the day. Every dose shows in Loop, in LoopFollow and in Nightscout.", table: "EveningWatch", comment: "High watch settings: explanation of automatic mode around the clock")
    }

    static var followsAIFooter: String {
        String(localized: "When the insight's AI says a correction is needed, the high watch suggests it, or gives it in Automatic. When the AI says wait, it waits. Every limit below still holds, and without a fresh assessment it uses its own rules.", table: "EveningWatch", comment: "High watch settings: footer under follow the AI")
    }

    static var from: String {
        String(localized: "From", table: "EveningWatch", comment: "High watch settings: start of the window")
    }

    static var to: String {
        String(localized: "To", table: "EveningWatch", comment: "High watch settings: end of the window")
    }

    static var givesItselfFrom: String {
        String(localized: "Gives itself from", table: "EveningWatch", comment: "High watch around the clock: start of the hours when automatic mode gives the dose")
    }

    static var allDayFooter: String {
        String(localized: "By day and at night it only suggests, also when Automatic is on. Look at what has been eaten and given before you give it.", table: "EveningWatch", comment: "High watch settings: footer when it watches around the clock")
    }

    static var lateFooter: String {
        String(localized: "From the late time until 06:00 both limits are 1 mmol/L higher and the dose is 60 %: glucose falls by itself more often after 23:00.", table: "EveningWatch", comment: "High watch settings: footer under the times")
    }

    static var glucoseHeader: String {
        String(localized: "Glucose", table: "EveningWatch", comment: "High watch settings: header above the glucose limits")
    }

    static var risingFrom: String {
        String(localized: "Rising from", table: "EveningWatch", comment: "High watch settings: the rising limit")
    }

    static var highFrom: String {
        String(localized: "High from", table: "EveningWatch", comment: "High watch settings: the high limit")
    }

    static var glucoseFooter: String {
        String(localized: "Rising: at or over the limit, up at least 0.3 over 15 minutes and 0.8 over half an hour. High: every reading for half an hour near the limit, and not falling.", table: "EveningWatch", comment: "High watch settings: footer under the glucose limits")
    }

    static var doseHeader: String {
        String(localized: "Dose", table: "EveningWatch", comment: "High watch settings: header above the dose settings")
    }

    static var doseAt12: String {
        String(localized: "Dose at 12 mmol/L", table: "EveningWatch", comment: "High watch settings: the starting dose")
    }

    static var learned: String {
        String(localized: "Learned", table: "EveningWatch", comment: "High watch settings: the dose it has learned")
    }

    static var reset: String {
        String(localized: "Reset", table: "EveningWatch", comment: "High watch settings: button that asks Loop to forget the learned dose")
    }

    static var dosesPerEvening: String {
        String(localized: "Doses per evening", table: "EveningWatch", comment: "High watch settings: doses per evening")
    }

    static var dosesPer6Hours: String {
        String(localized: "Doses per 6 hours", table: "EveningWatch", comment: "High watch around the clock: doses in any six hours")
    }

    static var atLeastBetween: String {
        String(localized: "At least between", table: "EveningWatch", comment: "High watch settings: minutes between doses")
    }

    static var minutesFormat: String {
        String(localized: "%d min", table: "EveningWatch", comment: "High watch settings: minutes (1: number)")
    }

    static var doseFooter: String {
        String(localized: "Under 10 mmol/L 65 % of the dose, under 12 80 %, never over 0.8 U or the maximum bolus. After each dose given it learns from the next three hours: smaller after a low, larger when glucose was still over 12 two hours on.", table: "EveningWatch", comment: "High watch settings: footer under the dose")
    }

    static var confirmAutomaticTitle: String {
        String(localized: "Give insulin automatically?", table: "EveningWatch", comment: "High watch: title of the confirmation before automatic mode is saved in Loop")
    }

    static var confirmAutomaticEvening: String {
        String(localized: "From %1$@ to %2$@ the high watch gives insulin by itself, without asking: up to %3$@ per evening. Outside those hours it never gives anything itself. Keep the low alerts on.", table: "EveningWatch", comment: "High watch: what automatic mode means (1: start of the window)(2: end of the window)(3: units per evening, with unit)")
    }

    static var confirmAutomaticAllDay: String {
        String(localized: "From %1$@ to %2$@ the high watch gives insulin by itself, without asking: up to %3$@ per 6 hours. Outside those hours it only suggests. Keep the low alerts on.", table: "EveningWatch", comment: "High watch around the clock: what automatic mode means (1: start of the hours)(2: end of the hours)(3: units per six hours, with unit)")
    }

    static var cancel: String {
        String(localized: "Cancel", table: "EveningWatch", comment: "High watch: cancels a confirmation")
    }

    static func minutes(_ value: Int) -> String {
        String(format: minutesFormat, value)
    }

    static func glucoseWithUnit(_ value: Double) -> String {
        mmol(value) + " mmol/L"
    }

    /// The footer under the mode picker, as in Loop.
    static func modeFooter(_ draft: EveningWatch.RemoteDraft) -> String {
        switch draft.mode {
        case .off: return modeOffFooter
        case .suggest: return modeSuggestFooter
        case .automatic: return draft.allDay ? modeAutomaticAllDayFooter : modeAutomaticFooter
        }
    }

    /// What saving Automatic means, with the draft's own hours and limit.
    static func confirmAutomatic(_ draft: EveningWatch.RemoteDraft) -> String {
        String(format: draft.allDay ? confirmAutomaticAllDay : confirmAutomaticEvening, clock(draft.start), clock(draft.end), unitsWithUnit(draft.maximumPerEvening))
    }
}
