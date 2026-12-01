// LoopFollow
// DaySetDraft.swift

// Editing one of Loop's two sets of settings — kindergarten days and home days — from here. Loop
// (from 1 December 2026) takes the usual therapy-settings command with `day-set` naming the set:
// for the set in use it changes Loop's settings as always; for the other set it keeps the new
// 06–17 in that set until Loop changes to it. From 17:00 to 06:00 both sets are the same, so that
// part can only be changed in the set in use, and Loop turns the command down if it differs.

import Foundation
import HealthKit

/// The set a therapy settings screen edits.
struct DaySetTarget: Identifiable, Equatable {
    /// "kindergarten" or "home".
    let kind: String
    /// Whether it is Loop's settings now.
    let isActive: Bool
    let set: LoopInsightDayProfiles.Set
    var dayStartHour: Int = 6
    var dayEndHour: Int = 17

    var id: String { kind }

    var name: String { LoopInsightDayProfiles.name(kind) }

    /// The settings a set holds; nothing else is sent with `day-set`.
    static let settings: [TherapySetting] = [.carbRatio, .insulinSensitivity, .basalRate]

    var dayStart: Int { dayStartHour * 3600 }
    var dayEnd: Int { dayEndHour * 3600 }

    func inDay(_ seconds: Int) -> Bool {
        seconds >= dayStart && seconds < dayEnd
    }
}

extension TherapySettingsDraft {
    /// A set as Loop shares it, in the profile's glucose unit and rounded like the profile, so an
    /// untouched schedule compares equal and is never sent. The maximum basal rate is kept from
    /// the profile only to bound the basal rates; it is never sent with a set.
    static func fromDaySet(_ set: LoopInsightDayProfiles.Set, glucoseUnit: HKUnit, maximumBasalRate: Double? = nil) -> TherapySettingsDraft {
        func entries(_ items: [LoopInsightDayProfiles.Item], convert: (Double) -> Double = { $0 }) -> [TherapyScheduleEntry] {
            TherapySchedule.sorted(items.map { TherapyScheduleEntry(start: Int($0.start.rounded()), value: convert($0.value)) })
        }
        var draft = TherapySettingsDraft(glucoseUnit: glucoseUnit)
        draft.carbRatios = TherapySchedule.rounded(entries(set.carbRatio), kind: .carbRatio, glucoseUnit: glucoseUnit)
        draft.basalRates = TherapySchedule.rounded(entries(set.basalRate), kind: .basalRate, glucoseUnit: glucoseUnit)
        draft.sensitivities = TherapySchedule.rounded(
            entries(set.insulinSensitivityMmol) { HKQuantity(unit: .millimolesPerLiter, doubleValue: $0).doubleValue(for: glucoseUnit) },
            kind: .insulinSensitivity, glucoseUnit: glucoseUnit
        )
        draft.maximumBasalRate = maximumBasalRate.map { TherapySchedule.round($0, digits: 3) }
        return draft
    }

    /// The draft as it goes to Loop. For the set not in use, the daytime is the draft's and the
    /// evening and night stay the set's: a daytime value that ran on past the daytime's end gets a
    /// row there that goes back to the shared value. The set in use is sent as edited.
    func keepingSharedPart(of original: TherapySettingsDraft, daySet: DaySetTarget) -> TherapySettingsDraft {
        guard !daySet.isActive else { return self }
        var copy = self
        for kind in TherapySettingKind.allCases {
            let day = entries(for: kind)
            let rest = original.entries(for: kind)
            guard !day.isEmpty, !rest.isEmpty else { continue }
            let merged = Self.merged(day: day, rest: rest, daySet: daySet)
            // Unchanged in effect: keep the set's own rows, so nothing is sent for it.
            copy.setEntries(Self.sameInEffect(merged, rest) ? rest : merged, for: kind)
        }
        return copy
    }

    /// `day`'s values in the daytime and `rest`'s outside it.
    static func merged(day: [TherapyScheduleEntry], rest: [TherapyScheduleEntry], daySet: DaySetTarget) -> [TherapyScheduleEntry] {
        let starts = Set([0, daySet.dayStart, daySet.dayEnd] + day.map(\.start).filter(daySet.inDay) + rest.map(\.start).filter { !daySet.inDay($0) }).sorted()
        var result = [TherapyScheduleEntry]()
        for start in starts {
            guard let value = TherapySchedule.value(at: start, in: daySet.inDay(start) ? day : rest) else { continue }
            if let last = result.last, abs(last.value - value) < 1e-9 { continue }
            result.append(TherapyScheduleEntry(start: start, value: value))
        }
        return result
    }

    /// Whether two schedules give the same value at every time of day.
    static func sameInEffect(_ a: [TherapyScheduleEntry], _ b: [TherapyScheduleEntry]) -> Bool {
        Set((a + b).map(\.start)).allSatisfy { time in
            guard let x = TherapySchedule.value(at: time, in: a), let y = TherapySchedule.value(at: time, in: b) else { return false }
            return abs(x - y) < 1e-9
        }
    }

    /// The `therapy-settings` block for one set: the changed schedules of the three a set holds,
    /// and `day-set`. Empty when nothing changed.
    func payload(from original: TherapySettingsDraft, daySet: DaySetTarget) -> [String: Any] {
        var block = keepingSharedPart(of: original, daySet: daySet).payload(from: original)
        let allowed = Set(DaySetTarget.settings.map(\.payloadKey) + ["insulin-sensitivity-unit"])
        for key in block.keys where !allowed.contains(key) {
            block.removeValue(forKey: key)
        }
        guard !block.isEmpty else { return [:] }
        block["day-set"] = daySet.kind
        return block
    }

    /// The schedules with a row in the evening or night (outside the set's daytime) added, changed or
    /// removed. For the set not in use these rows are shared with the set in use and can't be changed here.
    func sharedPartChanged(from original: TherapySettingsDraft, daySet: DaySetTarget) -> [TherapySetting] {
        DaySetTarget.settings.filter { setting in
            let kind: TherapySettingKind = setting == .carbRatio ? .carbRatio : setting == .basalRate ? .basalRate : .insulinSensitivity
            func night(_ entries: [TherapyScheduleEntry]) -> [TherapyScheduleEntry] {
                TherapySchedule.sorted(entries.filter { !daySet.inDay($0.start) })
            }
            return night(entries(for: kind)) != night(original.entries(for: kind))
        }
    }

    /// What stops a set from being sent: for the set not in use, a change to the shared evening and night.
    func daySetIssues(comparedTo original: TherapySettingsDraft, daySet: DaySetTarget) -> [TherapyIssue] {
        guard !daySet.isActive else { return [] }
        return sharedPartChanged(from: original, daySet: daySet).map {
            TherapyIssue(
                setting: $0,
                severity: .blocking,
                message: String(format: String(localized: "The evening and night (%1$@–%2$@) are shared by both sets. Change them in the set in use.", comment: "Day set editor: the set not in use can only change its daytime (1: end of daytime, e.g. 17)(2: start of daytime, e.g. 06)"),
                                String(format: "%02d", daySet.dayEndHour), String(format: "%02d", daySet.dayStartHour))
            )
        }
    }
}
