// LoopFollow
// LoopSettingsHistory.swift

// Loop's history of therapy settings changes (contract: settings history v1, 2 December 2026).
// Loop keeps every change — made in Loop, from LoopFollow, by an insight suggestion, by the day
// sets changing at 17:00, or by going back — in one food document in Nightscout. LoopFollow reads
// it, shows it, and can undo a change or go back to a point by sending an ordinary
// therapy-settings command, which Loop then records as a new entry.
//
// Glucose is always mg/dL in the document, insulin sensitivity mg/dL per unit, times seconds
// after midnight.

import Foundation
import HealthKit

/// The settings a snapshot can hold, in the contract's order.
enum LoopSettingsKey: String, CaseIterable, Identifiable {
    case carbRatio, insulinSensitivity, basalRate, correctionRange, preMealRange, workoutRange
    case suspendThreshold, maximumBasalRate, maximumBolus, insulinModel, dosingStrategy, closedLoop

    var id: String { rawValue }

    /// What a day set keeps; nothing else goes with `day-set`.
    var isDaySetSchedule: Bool { self == .carbRatio || self == .insulinSensitivity || self == .basalRate }

    /// The setting the therapy-settings command sends it as.
    var therapySetting: TherapySetting {
        switch self {
        case .carbRatio: return .carbRatio
        case .insulinSensitivity: return .insulinSensitivity
        case .basalRate: return .basalRate
        case .correctionRange: return .correctionRange
        case .preMealRange: return .preMealRange
        case .workoutRange: return .workoutRange
        case .suspendThreshold: return .glucoseSafetyLimit
        case .maximumBasalRate: return .maximumBasalRate
        case .maximumBolus: return .maximumBolus
        case .insulinModel: return .insulinModel
        case .dosingStrategy: return .dosingStrategy
        case .closedLoop: return .closedLoop
        }
    }
}

struct LoopSettingsScheduleItem: Equatable {
    var start: Int
    var value: Double
}

struct LoopSettingsRangeItem: Equatable {
    var start: Int
    var min: Double
    var max: Double
}

/// One setting's value.
enum LoopSettingsValue: Equatable {
    case schedule([LoopSettingsScheduleItem])
    case ranges([LoopSettingsRangeItem])
    case range(min: Double, max: Double)
    case number(Double)
    case text(String)
    case flag(Bool)

    /// Reads a key's value; nil when it is absent, null or not the right shape.
    static func read(_ raw: Any?, key: LoopSettingsKey) -> LoopSettingsValue? {
        func number(_ value: Any?) -> Double? {
            if let n = value as? NSNumber { return n.doubleValue }
            if let s = value as? String { return Double(s) }
            return nil
        }
        switch key {
        case .carbRatio, .insulinSensitivity, .basalRate:
            guard let list = raw as? [Any] else { return nil }
            let items = list.compactMap { item -> LoopSettingsScheduleItem? in
                guard let dict = item as? [String: Any], let start = number(dict["start"]), let value = number(dict["value"]) else { return nil }
                return LoopSettingsScheduleItem(start: Int(start.rounded()), value: value)
            }
            return items.isEmpty ? nil : .schedule(items.sorted { $0.start < $1.start })
        case .correctionRange:
            guard let list = raw as? [Any] else { return nil }
            let items = list.compactMap { item -> LoopSettingsRangeItem? in
                guard let dict = item as? [String: Any], let start = number(dict["start"]),
                      let min = number(dict["min"]), let max = number(dict["max"]) else { return nil }
                return LoopSettingsRangeItem(start: Int(start.rounded()), min: min, max: max)
            }
            return items.isEmpty ? nil : .ranges(items.sorted { $0.start < $1.start })
        case .preMealRange, .workoutRange:
            guard let dict = raw as? [String: Any], let min = number(dict["min"]), let max = number(dict["max"]) else { return nil }
            return .range(min: min, max: max)
        case .suspendThreshold, .maximumBasalRate, .maximumBolus:
            guard !(raw is Bool), let value = number(raw) else { return nil }
            return .number(value)
        case .insulinModel, .dosingStrategy:
            guard let text = raw as? String, !text.isEmpty else { return nil }
            return .text(text)
        case .closedLoop:
            guard let flag = raw as? Bool else { return nil }
            return .flag(flag)
        }
    }

    /// Equal for sending purposes: numbers within a hair.
    func same(as other: LoopSettingsValue?) -> Bool {
        guard let other else { return false }
        func close(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 1e-6 }
        switch (self, other) {
        case let (.schedule(a), .schedule(b)):
            return a.count == b.count && zip(a, b).allSatisfy { $0.start == $1.start && close($0.value, $1.value) }
        case let (.ranges(a), .ranges(b)):
            return a.count == b.count && zip(a, b).allSatisfy { $0.start == $1.start && close($0.min, $1.min) && close($0.max, $1.max) }
        case let (.range(a1, a2), .range(b1, b2)):
            return close(a1, b1) && close(a2, b2)
        case let (.number(a), .number(b)):
            return close(a, b)
        default:
            return self == other
        }
    }
}

/// Some or all settings; a missing key is a value the snapshot doesn't hold.
typealias LoopSettingsSnapshot = [LoopSettingsKey: LoopSettingsValue]

enum LoopSettingsSnapshotReader {
    static func read(_ raw: Any?) -> LoopSettingsSnapshot {
        guard let dict = raw as? [String: Any] else { return [:] }
        var snapshot = LoopSettingsSnapshot()
        for key in LoopSettingsKey.allCases {
            if let value = LoopSettingsValue.read(dict[key.rawValue], key: key) {
                snapshot[key] = value
            }
        }
        return snapshot
    }
}

struct LoopSettingsHistoryEntry: Identifiable, Equatable {
    enum Source: String {
        case loop
        case loopFollow
        case insight
        case daySwitch
        case revert
        case unknown
    }

    var id: String
    var date: Date
    var source: Source
    var by: String?
    /// nil: the settings in use; "kindergarten"/"home": the set not in use at the time.
    var daySet: String?
    var changed: [LoopSettingsKey]
    var before: LoopSettingsSnapshot
    var after: LoopSettingsSnapshot
    var revertOf: String?
    var revertable: Bool

    init(id: String, date: Date, source: Source, by: String? = nil, daySet: String? = nil, changed: [LoopSettingsKey],
         before: LoopSettingsSnapshot, after: LoopSettingsSnapshot, revertOf: String? = nil, revertable: Bool = true)
    {
        self.id = id
        self.date = date
        self.source = source
        self.by = by
        self.daySet = daySet
        self.changed = changed
        self.before = before
        self.after = after
        self.revertOf = revertOf
        self.revertable = revertable
    }

    /// An entry from the document; nil without an id or a date. Unknown keys in `changed` are left out.
    init?(json raw: [String: Any]) {
        guard let id = raw["id"] as? String, !id.isEmpty,
              let date = (raw["date"] as? String).flatMap(NightscoutUtils.parseDate)
        else { return nil }
        self.id = id
        self.date = date
        source = (raw["source"] as? String).flatMap(Source.init(rawValue:)) ?? .unknown
        by = raw["by"] as? String
        let set = raw["daySet"] as? String
        daySet = (set == "kindergarten" || set == "home") ? set : nil
        changed = ((raw["changed"] as? [Any]) ?? []).compactMap { ($0 as? String).flatMap(LoopSettingsKey.init(rawValue:)) }
        before = LoopSettingsSnapshotReader.read(raw["before"])
        after = LoopSettingsSnapshotReader.read(raw["after"])
        revertOf = raw["revertOf"] as? String
        revertable = (raw["revertable"] as? Bool) ?? (source != .daySwitch)
    }

    /// «Angre» is offered for a revertable entry that changed something.
    var canUndo: Bool { revertable && !changed.isEmpty }
    /// «Gå tilbake hit» only for a change to the settings in use.
    var canGoBack: Bool { revertable && daySet == nil }
}

/// What a revert sends: the keys to change, their values and what they are now.
struct LoopSettingsRevert: Equatable {
    enum Action: Equatable {
        /// «Angre denne endringen»: the entry's values before.
        case undo
        /// «Gå tilbake hit»: everything in use as it was right after the entry.
        case goBack
    }

    var action: Action
    var entryID: String
    /// The set the command goes to (`day-set`), or nil for the settings in use.
    var daySet: String?
    /// What is there now, for the keys sent and the rest of the schedules.
    var base: LoopSettingsSnapshot
    /// The values to send, only for keys that differ from `base`.
    var values: LoopSettingsSnapshot
    /// Keys that should change but have no value to send (absent in the history).
    var unsendable: [LoopSettingsKey]

    var keys: [LoopSettingsKey] { LoopSettingsKey.allCases.filter { values[$0] != nil } }
    var isEmpty: Bool { values.isEmpty }
}

struct LoopSettingsHistory: Equatable {
    static let documentID = "6c6f6f707365746869737431"

    struct DaySets: Equatable {
        var active: String?
        var kindergarten: LoopSettingsSnapshot?
        var home: LoopSettingsSnapshot?

        func set(_ kind: String) -> LoopSettingsSnapshot? {
            kind == "kindergarten" ? kindergarten : kind == "home" ? home : nil
        }
    }

    var updatedAt: Date?
    var current: LoopSettingsSnapshot
    var daySets: DaySets?
    /// Newest first.
    var entries: [LoopSettingsHistoryEntry]

    init(updatedAt: Date? = nil, current: LoopSettingsSnapshot, daySets: DaySets? = nil, entries: [LoopSettingsHistoryEntry]) {
        self.updatedAt = updatedAt
        self.current = current
        self.daySets = daySets
        self.entries = entries.sorted { $0.date > $1.date }
    }

    /// Reads Loop's document; broken entries are left out, never the whole.
    init?(document raw: [String: Any]) {
        guard raw["type"] as? String == LoopAlertNightscout.settingsHistoryType else { return nil }
        updatedAt = (raw["updatedAt"] as? String).flatMap(NightscoutUtils.parseDate)
        current = LoopSettingsSnapshotReader.read(raw["current"])
        if let sets = raw["daySets"] as? [String: Any] {
            daySets = DaySets(
                active: sets["active"] as? String,
                kindergarten: (sets["kindergarten"] as? [String: Any]).map(LoopSettingsSnapshotReader.read),
                home: (sets["home"] as? [String: Any]).map(LoopSettingsSnapshotReader.read)
            )
        } else {
            daySets = nil
        }
        entries = ((raw["entries"] as? [Any]) ?? [])
            .compactMap { ($0 as? [String: Any]).flatMap(LoopSettingsHistoryEntry.init(json:)) }
            .sorted { $0.date > $1.date }
    }

    static func find(in foods: [[String: Any]]) -> LoopSettingsHistory? {
        let docs = foods.filter { $0["type"] as? String == LoopAlertNightscout.settingsHistoryType }
        let raw = docs.first { ($0["_id"] as? String) == documentID } ?? docs.first
        return raw.flatMap(LoopSettingsHistory.init(document:))
    }

    func entry(_ id: String) -> LoopSettingsHistoryEntry? {
        entries.first { $0.id == id }
    }

    /// What a set holds now, or the settings in use for nil. Nil when the set isn't known (day sets off).
    func snapshot(daySet: String?) -> LoopSettingsSnapshot? {
        guard let daySet else { return current }
        return daySets?.set(daySet)
    }

    /// All settings in use as they were right after `entry`: from `current`, put back, newest
    /// first, what every later change to the settings in use replaced.
    func state(after entry: LoopSettingsHistoryEntry) -> LoopSettingsSnapshot {
        var state = current
        for later in entries.sorted(by: { $0.date > $1.date }) where later.date > entry.date && later.daySet == nil {
            for key in later.changed {
                state[key] = later.before[key]
            }
        }
        return state
    }

    /// «Angre denne endringen» or «Gå tilbake hit» for an entry; nil when it can't be done (not
    /// revertable, a point for a day set, or the set isn't known any more).
    func revert(_ action: LoopSettingsRevert.Action, entry: LoopSettingsHistoryEntry) -> LoopSettingsRevert? {
        guard entry.revertable else { return nil }
        switch action {
        case .undo:
            guard let base = snapshot(daySet: entry.daySet) else { return nil }
            var values = LoopSettingsSnapshot()
            var unsendable: [LoopSettingsKey] = []
            for key in entry.changed where entry.daySet == nil || key.isDaySetSchedule {
                guard let value = entry.before[key] else {
                    if base[key] != nil { unsendable.append(key) }
                    continue
                }
                if !value.same(as: base[key]) { values[key] = value }
            }
            return LoopSettingsRevert(action: .undo, entryID: entry.id, daySet: entry.daySet, base: base, values: values, unsendable: unsendable)
        case .goBack:
            guard entry.daySet == nil else { return nil }
            let target = state(after: entry)
            var values = LoopSettingsSnapshot()
            var unsendable: [LoopSettingsKey] = []
            for key in LoopSettingsKey.allCases {
                guard let value = target[key] else {
                    if current[key] != nil { unsendable.append(key) }
                    continue
                }
                if !value.same(as: current[key]) { values[key] = value }
            }
            return LoopSettingsRevert(action: .goBack, entryID: entry.id, daySet: nil, base: current, values: values, unsendable: unsendable)
        }
    }

    /// For a switch at 17:00: which set Loop changed to, when the entry's schedules match one.
    func switchedTo(_ entry: LoopSettingsHistoryEntry) -> String? {
        guard entry.source == .daySwitch, let daySets else { return nil }
        let keys = entry.changed.filter { $0.isDaySetSchedule && entry.after[$0] != nil }
        guard !keys.isEmpty else { return daySets.active }
        func matches(_ set: LoopSettingsSnapshot?) -> Bool {
            guard let set else { return false }
            return keys.allSatisfy { entry.after[$0]?.same(as: set[$0]) == true }
        }
        let kindergarten = matches(daySets.kindergarten)
        let home = matches(daySets.home)
        if kindergarten != home { return kindergarten ? "kindergarten" : "home" }
        return nil
    }
}

// MARK: - Sending a revert

extension TherapySettingsDraft {
    /// A snapshot as a draft in mg/dL, so the values go back exactly as Loop recorded them.
    static func from(snapshot: LoopSettingsSnapshot) -> TherapySettingsDraft {
        var draft = TherapySettingsDraft(glucoseUnit: .milligramsPerDeciliter)
        func schedule(_ key: LoopSettingsKey) -> [TherapyScheduleEntry] {
            guard case let .schedule(items) = snapshot[key] else { return [] }
            return items.map { TherapyScheduleEntry(start: $0.start, value: $0.value) }
        }
        func range(_ key: LoopSettingsKey) -> ClosedRange<Double>? {
            guard case let .range(min, max) = snapshot[key] else { return nil }
            return min ... Swift.max(min, max)
        }
        func number(_ key: LoopSettingsKey) -> Double? {
            guard case let .number(value) = snapshot[key] else { return nil }
            return value
        }
        func text(_ key: LoopSettingsKey) -> String? {
            guard case let .text(value) = snapshot[key] else { return nil }
            return value
        }
        draft.carbRatios = schedule(.carbRatio)
        draft.sensitivities = schedule(.insulinSensitivity)
        draft.basalRates = schedule(.basalRate)
        if case let .ranges(items) = snapshot[.correctionRange] {
            draft.correctionRanges = items.map { TherapyRangeEntry(start: $0.start, low: $0.min, high: $0.max) }
        }
        draft.preMealRange = range(.preMealRange)
        draft.workoutRange = range(.workoutRange)
        draft.suspendThreshold = number(.suspendThreshold)
        draft.maximumBasalRate = number(.maximumBasalRate)
        draft.maximumBolus = number(.maximumBolus)
        draft.insulinModel = text(.insulinModel)
        draft.dosingStrategy = text(.dosingStrategy)
        if case let .flag(value) = snapshot[.closedLoop] { draft.closedLoop = value }
        return draft
    }
}

extension LoopSettingsRevert {
    /// The `therapy-settings` block: the keys to change, in mg/dL, with `day-set` for a set. For
    /// the set not in use the shared evening and night stay as they are, as when the set is edited.
    /// Empty when nothing would change.
    func payload(activeDaySet: String?, dayStartHour: Int = 6, dayEndHour: Int = 17) -> [String: Any] {
        let original = TherapySettingsDraft.from(snapshot: base)
        var merged = base
        for (key, value) in values { merged[key] = value }
        let target = TherapySettingsDraft.from(snapshot: merged)
        guard let daySet else { return target.payload(from: original) }
        let set = LoopInsightDayProfiles.Set(carbRatio: [], insulinSensitivityMmol: [], basalRate: [])
        let daySetTarget = DaySetTarget(kind: daySet, isActive: activeDaySet == daySet, set: set, dayStartHour: dayStartHour, dayEndHour: dayEndHour)
        return target.payload(from: original, daySet: daySetTarget)
    }
}

// MARK: - Readable change lines

/// «Karbohydratfaktor 06:00: 18 → 16 g/E», «Basal 14:00 lagt til: 0,3 E/t», «Målområde: 5,5–6,7 →
/// 5,0–6,0 mmol/L». Glucose in mmol/L when the user's unit is mmol.
enum LoopSettingsChangeFormatter {
    static func name(_ key: LoopSettingsKey) -> String {
        switch key {
        case .carbRatio: return String(localized: "Carb ratio", table: "SettingsHistory", comment: "Setting name in a change line")
        case .insulinSensitivity: return String(localized: "Insulin sensitivity", table: "SettingsHistory", comment: "Setting name in a change line")
        case .basalRate: return String(localized: "Basal", table: "SettingsHistory", comment: "Setting name in a change line")
        case .correctionRange: return String(localized: "Correction range", table: "SettingsHistory", comment: "Setting name in a change line")
        case .preMealRange: return String(localized: "Pre-meal range", table: "SettingsHistory", comment: "Setting name in a change line")
        case .workoutRange: return String(localized: "Workout range", table: "SettingsHistory", comment: "Setting name in a change line")
        case .suspendThreshold: return String(localized: "Glucose safety limit", table: "SettingsHistory", comment: "Setting name in a change line")
        case .maximumBasalRate: return String(localized: "Maximum basal", table: "SettingsHistory", comment: "Setting name in a change line")
        case .maximumBolus: return String(localized: "Maximum bolus", table: "SettingsHistory", comment: "Setting name in a change line")
        case .insulinModel: return String(localized: "Insulin model", table: "SettingsHistory", comment: "Setting name in a change line")
        case .dosingStrategy: return String(localized: "Dosing strategy", table: "SettingsHistory", comment: "Setting name in a change line")
        case .closedLoop: return String(localized: "Closed loop", table: "SettingsHistory", comment: "Setting name in a change line")
        }
    }

    static func unit(_ key: LoopSettingsKey, mmol: Bool) -> String {
        switch key {
        case .carbRatio: return String(localized: "g/U", table: "SettingsHistory", comment: "Unit: grams of carbs per unit of insulin")
        case .basalRate, .maximumBasalRate: return String(localized: "U/h", table: "SettingsHistory", comment: "Unit: units of insulin per hour")
        case .maximumBolus: return String(localized: "U", table: "SettingsHistory", comment: "Unit: units of insulin")
        case .insulinSensitivity:
            return mmol ? String(localized: "mmol/L/U", table: "SettingsHistory", comment: "Unit: mmol/L per unit of insulin")
                : String(localized: "mg/dL/U", table: "SettingsHistory", comment: "Unit: mg/dL per unit of insulin")
        case .correctionRange, .preMealRange, .workoutRange, .suspendThreshold: return mmol ? "mmol/L" : "mg/dL"
        case .insulinModel, .dosingStrategy, .closedLoop: return ""
        }
    }

    static func format(_ value: Double, digits: Int, minimumDigits: Int = 0, locale: Locale) -> String {
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = false
        formatter.minimumFractionDigits = minimumDigits
        formatter.maximumFractionDigits = digits
        return formatter.string(from: value as NSNumber) ?? "\(value)"
    }

    /// A number in the setting's unit as shown (glucose converted to mmol/L when asked).
    static func number(_ value: Double, key: LoopSettingsKey, mmol: Bool, locale: Locale) -> String {
        switch key {
        case .carbRatio: return format(value, digits: 1, locale: locale)
        case .basalRate, .maximumBasalRate: return format(value, digits: 3, locale: locale)
        case .maximumBolus: return format(value, digits: 2, locale: locale)
        case .insulinSensitivity, .correctionRange, .preMealRange, .workoutRange, .suspendThreshold:
            return mmol ? format(value / 18.0182, digits: 1, minimumDigits: 1, locale: locale) : format(value, digits: 0, locale: locale)
        case .insulinModel, .dosingStrategy, .closedLoop: return format(value, digits: 2, locale: locale)
        }
    }

    static func describe(_ value: LoopSettingsValue?, key: LoopSettingsKey, mmol: Bool, locale: Locale) -> String {
        switch value {
        case nil: return "–"
        case let .number(v)?: return number(v, key: key, mmol: mmol, locale: locale)
        case let .range(min, max)?: return number(min, key: key, mmol: mmol, locale: locale) + "–" + number(max, key: key, mmol: mmol, locale: locale)
        case let .text(text)?:
            return key == .insulinModel ? InsulinModelOption.title(for: text) : DosingStrategyOption.title(for: text)
        case let .flag(on)?:
            return on ? String(localized: "On", table: "SettingsHistory", comment: "Closed loop on") : String(localized: "Off", table: "SettingsHistory", comment: "Closed loop off")
        case let .schedule(items)?:
            return items.map { TherapySchedule.timeString($0.start) + " " + number($0.value, key: key, mmol: mmol, locale: locale) }.joined(separator: ", ")
        case let .ranges(items)?:
            return items.map { TherapySchedule.timeString($0.start) + " " + number($0.min, key: key, mmol: mmol, locale: locale) + "–" + number($0.max, key: key, mmol: mmol, locale: locale) }.joined(separator: ", ")
        }
    }

    private static func withUnit(_ text: String, key: LoopSettingsKey, mmol: Bool) -> String {
        let unit = unit(key, mmol: mmol)
        return unit.isEmpty ? text : "\(text) \(unit)"
    }

    /// The lines for one setting going from `before` to `after`: a line per changed, added or
    /// removed time for a schedule, one line otherwise. Empty when nothing shows a difference.
    static func lines(_ key: LoopSettingsKey, before: LoopSettingsValue?, after: LoopSettingsValue?, mmol: Bool, locale: Locale = .current) -> [String] {
        let name = name(key)
        func timed(_ value: LoopSettingsValue?) -> [Int: String]? {
            switch value {
            case let .schedule(items)?:
                return Dictionary(items.map { ($0.start, number($0.value, key: key, mmol: mmol, locale: locale)) }, uniquingKeysWith: { first, _ in first })
            case let .ranges(items)?:
                return Dictionary(items.map { ($0.start, number($0.min, key: key, mmol: mmol, locale: locale) + "–" + number($0.max, key: key, mmol: mmol, locale: locale)) }, uniquingKeysWith: { first, _ in first })
            default:
                return nil
            }
        }
        let isSchedule = [.carbRatio, .insulinSensitivity, .basalRate, .correctionRange].contains(key)
        if isSchedule {
            let old = timed(before) ?? [:]
            let new = timed(after) ?? [:]
            let lines: [String] = Set(old.keys).union(new.keys).sorted().compactMap { start in
                let time = TherapySchedule.timeString(start)
                switch (old[start], new[start]) {
                case let (a?, b?) where a != b:
                    return "\(name) \(time): \(a) → " + withUnit(b, key: key, mmol: mmol)
                case let (nil, b?):
                    return String(format: String(localized: "%1$@ %2$@ added: %3$@", table: "SettingsHistory", comment: "Change line: a new time in a schedule (1: setting, 2: time, 3: value with unit)"),
                                  name, time, withUnit(b, key: key, mmol: mmol))
                case let (a?, nil):
                    return String(format: String(localized: "%1$@ %2$@ removed (was %3$@)", table: "SettingsHistory", comment: "Change line: a time taken out of a schedule (1: setting, 2: time, 3: old value with unit)"),
                                  name, time, withUnit(a, key: key, mmol: mmol))
                default:
                    return nil
                }
            }
            return lines
        }
        let a = describe(before, key: key, mmol: mmol, locale: locale)
        let b = describe(after, key: key, mmol: mmol, locale: locale)
        guard a != b else { return [] }
        return ["\(name): \(a) → " + withUnit(b, key: key, mmol: mmol)]
    }

    /// Every line of an entry, in the order of its `changed`.
    static func lines(for entry: LoopSettingsHistoryEntry, mmol: Bool, locale: Locale = .current) -> [String] {
        entry.changed.flatMap { lines($0, before: entry.before[$0], after: entry.after[$0], mmol: mmol, locale: locale) }
    }

    /// What a revert sends, from what is there now.
    static func lines(for revert: LoopSettingsRevert, mmol: Bool, locale: Locale = .current) -> [String] {
        revert.keys.flatMap { lines($0, before: revert.base[$0], after: revert.values[$0], mmol: mmol, locale: locale) }
    }
}
