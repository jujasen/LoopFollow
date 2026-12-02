// LoopFollow
// LoopSettingsHistoryTests.swift

import Foundation
import HealthKit
@testable import LoopFollow
import Testing

/// Loop's settings history as LoopFollow reads it: the document, the readable change lines, and what
/// «Angre denne endringen» and «Gå tilbake hit» send.
struct LoopSettingsHistoryTests {
    private static let en = Locale(identifier: "en_US")

    private static func iso(_ offset: TimeInterval) -> String {
        LoopAlertNightscout.iso(Date(timeIntervalSince1970: 1_796_000_000 + offset))
    }

    private static func cr(_ items: [(Int, Double)]) -> [[String: Any]] {
        items.map { ["start": $0.0, "value": $0.1] }
    }

    /// Three changes in use (oldest first: carb ratio, basal, ISF + max bolus), one to the home set,
    /// and a switch at 17:00.
    private static func document() -> [String: Any] {
        [
            "_id": LoopSettingsHistory.documentID,
            "type": "loopSettingsHistory",
            "version": 1,
            "created_at": "2026-01-01T00:00:00.000Z",
            "updatedAt": iso(5000),
            "current": [
                "carbRatio": cr([(0, 20), (21600, 16)]),
                "insulinSensitivity": cr([(0, 300)]),
                "basalRate": cr([(0, 0.3), (43200, 0.3)]),
                "correctionRange": [["start": 0, "min": 99, "max": 120]],
                "preMealRange": ["min": 80, "max": 100],
                "workoutRange": NSNull(),
                "suspendThreshold": 70,
                "maximumBasalRate": 1.5,
                "maximumBolus": 2.5,
                "insulinModel": "fiasp",
                "dosingStrategy": "automaticBolus",
                "closedLoop": true,
            ],
            "daySets": [
                "active": "kindergarten",
                "kindergarten": ["carbRatio": cr([(0, 20), (21600, 16)]), "insulinSensitivity": cr([(0, 300)]), "basalRate": cr([(0, 0.3), (43200, 0.3)])],
                "home": ["carbRatio": cr([(0, 20), (21600, 14)]), "insulinSensitivity": cr([(0, 300)]), "basalRate": cr([(0, 0.3)])],
            ],
            "entries": [
                // Newest first, as Loop writes them.
                ["id": "h-5", "date": iso(4000), "source": "daySwitch", "by": "Loop-telefonen", "daySet": NSNull(), "changed": ["carbRatio"],
                 "before": ["carbRatio": cr([(0, 20), (21600, 14)])], "after": ["carbRatio": cr([(0, 20), (21600, 16)])], "revertOf": NSNull(), "revertable": false],
                ["id": "h-4", "date": iso(3000), "source": "loopFollow", "by": "Julia", "daySet": "home", "changed": ["carbRatio"],
                 "before": ["carbRatio": cr([(0, 20), (21600, 15)])], "after": ["carbRatio": cr([(0, 20), (21600, 14)])], "revertable": true],
                ["id": "h-3", "date": iso(2000), "source": "insight", "daySet": NSNull(), "changed": ["insulinSensitivity", "maximumBolus", "glucoseBasedPartialApplication"],
                 "before": ["insulinSensitivity": cr([(0, 280)]), "maximumBolus": 3], "after": ["insulinSensitivity": cr([(0, 300)]), "maximumBolus": 2.5], "revertable": true],
                ["id": "h-2", "date": iso(1000), "source": "loop", "daySet": NSNull(), "changed": ["basalRate"],
                 "before": ["basalRate": cr([(0, 0.35)])], "after": ["basalRate": cr([(0, 0.3), (43200, 0.3)])], "revertable": true],
                ["id": "h-1", "date": iso(0), "source": "loopFollow", "daySet": NSNull(), "changed": ["carbRatio"],
                 "before": ["carbRatio": cr([(0, 20), (21600, 18)])], "after": ["carbRatio": cr([(0, 20), (21600, 16)])], "revertable": true],
                ["id": "", "date": iso(10)],
                ["id": "no-date"],
            ],
        ]
    }

    /// The payload as Loop receives it (JSON), so numbers compare whatever Swift type built them.
    private static func json(_ payload: [String: Any]) throws -> [String: Any] {
        try #require(JSONSerialization.jsonObject(with: JSONSerialization.data(withJSONObject: payload)) as? [String: Any])
    }

    private static func entry(_ history: LoopSettingsHistory, _ id: String) throws -> LoopSettingsHistoryEntry {
        guard let entry = history.entry(id) else { throw CocoaError(.coderValueNotFound) }
        return entry
    }

    private static func history() throws -> LoopSettingsHistory {
        try #require(LoopSettingsHistory(document: document()))
    }

    // MARK: Parsing

    @Test func documentParses() throws {
        let history = try Self.history()
        #expect(history.entries.map(\.id) == ["h-5", "h-4", "h-3", "h-2", "h-1"])
        #expect(history.current[.carbRatio] == .schedule([.init(start: 0, value: 20), .init(start: 21600, value: 16)]))
        #expect(history.current[.correctionRange] == .ranges([.init(start: 0, min: 99, max: 120)]))
        #expect(history.current[.preMealRange] == .range(min: 80, max: 100))
        #expect(history.current[.workoutRange] == nil)
        #expect(history.current[.suspendThreshold] == .number(70))
        #expect(history.current[.insulinModel] == .text("fiasp"))
        #expect(history.current[.closedLoop] == .flag(true))
        #expect(history.daySets?.active == "kindergarten")
        #expect(history.daySets?.home?[.carbRatio] == .schedule([.init(start: 0, value: 20), .init(start: 21600, value: 14)]))

        let h3 = try Self.entry(history, "h-3")
        #expect(h3.source == .insight)
        #expect(h3.changed == [.insulinSensitivity, .maximumBolus]) // the unknown key is left out
        #expect(h3.daySet == nil)
        let h4 = try Self.entry(history, "h-4")
        #expect(h4.daySet == "home")
        #expect(h4.by == "Julia")
        let h5 = try Self.entry(history, "h-5")
        #expect(h5.source == .daySwitch)
        #expect(!h5.revertable && !h5.canUndo && !h5.canGoBack)
        #expect(h4.canUndo && !h4.canGoBack)
    }

    @Test func historyIsFoundAmongFoodsAndIsNeverAFood() {
        let foods: [[String: Any]] = [["_id": "x", "type": "food", "name": "Brød", "carbs": 10], Self.document()]
        #expect(LoopSettingsHistory.find(in: foods)?.entries.count == 5)
        #expect(LoopSettingsHistory.find(in: [["_id": "x", "type": "food"]]) == nil)
        #expect(LoopSettingsHistory(document: ["type": "loopAlertState"]) == nil)
        #expect(FavoriteFoodSyncDocument.parse(Self.document()) == nil)
        // An empty, new document is read too.
        let empty = LoopSettingsHistory(document: ["type": "loopSettingsHistory", "entries": []])
        #expect(empty?.entries.isEmpty == true)
        #expect(empty?.daySets == nil)
    }

    @Test func switchSaysWhichSet() throws {
        let history = try Self.history()
        #expect(history.switchedTo(try Self.entry(history, "h-5")) == "kindergarten")
        #expect(history.switchedTo(try Self.entry(history, "h-1")) == nil)
    }

    // MARK: Change lines

    @Test func scheduleLines() {
        let before = LoopSettingsValue.schedule([.init(start: 0, value: 20), .init(start: 21600, value: 18), .init(start: 64800, value: 12)])
        let after = LoopSettingsValue.schedule([.init(start: 0, value: 20), .init(start: 21600, value: 16), .init(start: 50400, value: 9)])
        let lines = LoopSettingsChangeFormatter.lines(.carbRatio, before: before, after: after, mmol: true, locale: Self.en)
        #expect(lines == [
            "Carb ratio 06:00: 18 → 16 g/U",
            "Carb ratio 14:00 added: 9 g/U",
            "Carb ratio 18:00 removed (was 12 g/U)",
        ])
        let basal = LoopSettingsChangeFormatter.lines(.basalRate, before: .schedule([.init(start: 43200, value: 0.35)]), after: .schedule([.init(start: 43200, value: 0.3)]), mmol: true, locale: Self.en)
        #expect(basal == ["Basal 12:00: 0.35 → 0.3 U/h"])
        // Norwegian decimals.
        let nb = LoopSettingsChangeFormatter.lines(.basalRate, before: .schedule([.init(start: 43200, value: 0.35)]), after: .schedule([.init(start: 43200, value: 0.3)]), mmol: true, locale: Locale(identifier: "nb_NO"))
        #expect(nb.first?.contains("0,35 → 0,3") == true)
    }

    @Test func glucoseLinesFollowTheUnit() {
        let isf = LoopSettingsChangeFormatter.lines(.insulinSensitivity, before: .schedule([.init(start: 0, value: 280)]), after: .schedule([.init(start: 0, value: 300)]), mmol: true, locale: Self.en)
        #expect(isf == ["Insulin sensitivity 00:00: 15.5 → 16.6 mmol/L/U"])
        let isfMg = LoopSettingsChangeFormatter.lines(.insulinSensitivity, before: .schedule([.init(start: 0, value: 280)]), after: .schedule([.init(start: 0, value: 300)]), mmol: false, locale: Self.en)
        #expect(isfMg == ["Insulin sensitivity 00:00: 280 → 300 mg/dL/U"])
        let range = LoopSettingsChangeFormatter.lines(.correctionRange, before: .ranges([.init(start: 0, min: 99, max: 120)]), after: .ranges([.init(start: 0, min: 90, max: 108)]), mmol: true, locale: Self.en)
        #expect(range == ["Correction range 00:00: 5.5–6.7 → 5.0–6.0 mmol/L"])
        let preMeal = LoopSettingsChangeFormatter.lines(.preMealRange, before: .range(min: 80, max: 100), after: nil, mmol: false, locale: Self.en)
        #expect(preMeal == ["Pre-meal range: 80–100 → – mg/dL"])
        let limit = LoopSettingsChangeFormatter.lines(.suspendThreshold, before: .number(70), after: .number(75.6), mmol: true, locale: Self.en)
        #expect(limit == ["Glucose safety limit: 3.9 → 4.2 mmol/L"])
    }

    @Test func singleValueLines() {
        #expect(LoopSettingsChangeFormatter.lines(.maximumBolus, before: .number(3), after: .number(2.5), mmol: true, locale: Self.en) == ["Maximum bolus: 3 → 2.5 U"])
        #expect(LoopSettingsChangeFormatter.lines(.closedLoop, before: .flag(true), after: .flag(false), mmol: true, locale: Self.en) == ["Closed loop: On → Off"])
        #expect(LoopSettingsChangeFormatter.lines(.insulinModel, before: .text("fiasp"), after: .text("lyumjev"), mmol: true, locale: Self.en) == ["Insulin model: Fiasp → Lyumjev"])
        // Nothing visible changed: no line.
        #expect(LoopSettingsChangeFormatter.lines(.maximumBolus, before: .number(3), after: .number(3), mmol: true, locale: Self.en).isEmpty)
    }

    @Test func entryLines() throws {
        let history = try Self.history()
        let lines = LoopSettingsChangeFormatter.lines(for: try Self.entry(history, "h-3"), mmol: false, locale: Self.en)
        #expect(lines == ["Insulin sensitivity 00:00: 280 → 300 mg/dL/U", "Maximum bolus: 3 → 2.5 U"])
    }

    // MARK: Undo and go back

    @Test func undoSendsTheValuesBefore() throws {
        let history = try Self.history()
        let revert = try #require(history.revert(.undo, entry: try Self.entry(history, "h-3")))
        #expect(revert.daySet == nil)
        #expect(revert.keys == [.insulinSensitivity, .maximumBolus])
        #expect(revert.values[.insulinSensitivity] == .schedule([.init(start: 0, value: 280)]))
        #expect(revert.values[.maximumBolus] == .number(3))
        #expect(LoopSettingsChangeFormatter.lines(for: revert, mmol: false, locale: Self.en) == ["Insulin sensitivity 00:00: 300 → 280 mg/dL/U", "Maximum bolus: 2.5 → 3 U"])

        let payload = try Self.json(revert.payload(activeDaySet: "kindergarten"))
        #expect(payload["insulin-sensitivity"] as? [[String: Double]] == [["start": 0, "value": 280]])
        #expect(payload["insulin-sensitivity-unit"] as? String == "mg/dL")
        #expect(payload["maximum-bolus"] as? Double == 3)
        #expect(payload["carb-ratio"] == nil)
        #expect(payload["day-set"] == nil)
    }

    @Test func undoOfADaySetChangeGoesToThatSet() throws {
        let history = try Self.history()
        let revert = try #require(history.revert(.undo, entry: try Self.entry(history, "h-4")))
        #expect(revert.daySet == "home")
        #expect(revert.values[.carbRatio] == .schedule([.init(start: 0, value: 20), .init(start: 21600, value: 15)]))
        // Compared with the home set now, not the settings in use.
        #expect(revert.base[.carbRatio] == .schedule([.init(start: 0, value: 20), .init(start: 21600, value: 14)]))
        let payload = try Self.json(revert.payload(activeDaySet: "kindergarten"))
        #expect(payload["day-set"] as? String == "home")
        #expect(payload["carb-ratio"] != nil)
        #expect(Set(payload.keys).isSubset(of: ["carb-ratio", "insulin-sensitivity", "insulin-sensitivity-unit", "basal-rate", "day-set"]))
        // No «Gå tilbake hit» for a set.
        #expect(history.revert(.goBack, entry: try Self.entry(history, "h-4")) == nil)
    }

    @Test func undoIsEmptyWhenAlreadyLikeThat() throws {
        var history = try Self.history()
        history.current[.maximumBolus] = .number(3)
        history.current[.insulinSensitivity] = .schedule([.init(start: 0, value: 280)])
        let revert = try #require(history.revert(.undo, entry: try Self.entry(history, "h-3")))
        #expect(revert.isEmpty)
        #expect(revert.payload(activeDaySet: nil).isEmpty)
    }

    @Test func goBackPutsBackEveryLaterChangeInUse() throws {
        let history = try Self.history()
        // Right after h-1: h-2 (basal) and h-3 (ISF, max bolus) undone; h-4 is the home set and the
        // switch (h-5) puts back its own before-value for the carb ratio.
        let revert = try #require(history.revert(.goBack, entry: try Self.entry(history, "h-1")))
        #expect(revert.keys == [.carbRatio, .insulinSensitivity, .basalRate, .maximumBolus])
        #expect(revert.values[.basalRate] == .schedule([.init(start: 0, value: 0.35)]))
        #expect(revert.values[.insulinSensitivity] == .schedule([.init(start: 0, value: 280)]))
        #expect(revert.values[.maximumBolus] == .number(3))
        #expect(revert.values[.carbRatio] == .schedule([.init(start: 0, value: 20), .init(start: 21600, value: 14)]))

        // Right after the newest change in use: nothing to send.
        let latest = try #require(history.revert(.goBack, entry: try Self.entry(history, "h-3")))
        #expect(latest.keys == [.carbRatio])
        let afterSwitch = history.state(after: try Self.entry(history, "h-5"))
        #expect(afterSwitch == history.current)

        let payload = try Self.json(revert.payload(activeDaySet: "kindergarten"))
        #expect(payload["day-set"] == nil)
        #expect(payload["basal-rate"] as? [[String: Double]] == [["start": 0, "value": 0.35]])
        #expect(payload["maximum-bolus"] as? Double == 3)
        #expect(payload["suspend-threshold"] == nil)
    }

    @Test func notRevertableEntriesGiveNothing() throws {
        let history = try Self.history()
        let h5 = try Self.entry(history, "h-5")
        #expect(history.revert(.undo, entry: h5) == nil)
        #expect(history.revert(.goBack, entry: h5) == nil)
    }

    @Test func keysWithoutAnEarlierValueAreNotSent() {
        let entry = LoopSettingsHistoryEntry(id: "a", date: Date(), source: .loop, changed: [.workoutRange, .maximumBolus],
                                             before: [.maximumBolus: .number(2)], after: [.workoutRange: .range(min: 140, max: 160), .maximumBolus: .number(3)])
        let history = LoopSettingsHistory(current: [.workoutRange: .range(min: 140, max: 160), .maximumBolus: .number(3)], entries: [entry])
        let revert = history.revert(.undo, entry: entry)
        #expect(revert?.keys == [.maximumBolus])
        #expect(revert?.unsendable == [.workoutRange])
    }
}
