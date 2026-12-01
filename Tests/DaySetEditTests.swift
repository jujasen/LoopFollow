// LoopFollow
// DaySetEditTests.swift

import Foundation
import HealthKit
@testable import LoopFollow
import Testing

/// Changing one of Loop's two day sets from here, and turning Loop's suggestions on or undoing them.
struct DaySetEditTests {
    private typealias Item = LoopInsightDayProfiles.Item

    /// Walter's kindergarten set as Loop shared it on 1 December 2026.
    private static let kindergarten = LoopInsightDayProfiles.Set(
        carbRatio: [Item(start: 0, value: 15), Item(start: 21600, value: 10), Item(start: 28800, value: 11), Item(start: 36000, value: 10), Item(start: 48600, value: 18), Item(start: 64800, value: 16)],
        insulinSensitivityMmol: [Item(start: 0, value: 14), Item(start: 48600, value: 18), Item(start: 54000, value: 15), Item(start: 72000, value: 14)],
        basalRate: [Item(start: 0, value: 0.15), Item(start: 10800, value: 0.1), Item(start: 72000, value: 0.25)]
    )

    private static func target(active: Bool = false) -> DaySetTarget {
        DaySetTarget(kind: "kindergarten", isActive: active, set: kindergarten)
    }

    private static func draft() -> TherapySettingsDraft {
        TherapySettingsDraft.fromDaySet(kindergarten, glucoseUnit: .millimolesPerLiter, maximumBasalRate: 2)
    }

    private static func setting(_ draft: inout TherapySettingsDraft, _ kind: TherapySettingKind, at start: Int, to value: Double) {
        var entries = draft.entries(for: kind)
        if let index = entries.firstIndex(where: { $0.start == start }) {
            entries[index].value = value
        } else {
            entries.append(TherapyScheduleEntry(start: start, value: value))
        }
        draft.setEntries(TherapySchedule.sorted(entries), for: kind)
    }

    // MARK: - Payload

    @Test("a changed daytime is sent as the whole schedule, with the set's name")
    func payloadCarriesTheDaySet() throws {
        let original = Self.draft()
        var draft = original
        Self.setting(&draft, .carbRatio, at: 36000, to: 9)
        let payload = draft.payload(from: original, daySet: Self.target())
        #expect(payload["day-set"] as? String == "kindergarten")
        let ratios = try #require(payload["carb-ratio"] as? [[String: Any]])
        #expect(ratios.count == 6)
        #expect(ratios.first { $0["start"] as? Int == 36000 }?["value"] as? Double == 9)
        #expect(ratios.first { $0["start"] as? Int == 64800 }?["value"] as? Double == 16)
        #expect(payload["basal-rate"] == nil)
        #expect(payload["insulin-sensitivity"] == nil)
        #expect(Set(payload.keys) == ["carb-ratio", "day-set"])
    }

    @Test("an untouched set sends nothing, not even its name")
    func unchangedSetSendsNothing() {
        let original = Self.draft()
        #expect(original.payload(from: original, daySet: Self.target()).isEmpty)
    }

    @Test("nothing but the three schedules goes with a set")
    func onlyTheSetsSchedulesAreSent() throws {
        let original = Self.draft()
        var draft = original
        draft.maximumBasalRate = 3
        draft.closedLoop = false
        Self.setting(&draft, .basalRate, at: 10800, to: 0.2)
        Self.setting(&draft, .insulinSensitivity, at: 48600, to: 16)
        let payload = draft.payload(from: original, daySet: Self.target(active: true))
        #expect(Set(payload.keys) == ["basal-rate", "insulin-sensitivity", "insulin-sensitivity-unit", "day-set"])
        #expect(payload["insulin-sensitivity-unit"] as? String == "mmol/L")
        let basal = try #require(payload["basal-rate"] as? [[String: Any]])
        #expect(basal.first { $0["start"] as? Int == 10800 }?["value"] as? Double == 0.2)
    }

    @Test("sensitivity in mmol/L is shown and sent in the profile's unit")
    func sensitivityFollowsTheProfileUnit() throws {
        let original = TherapySettingsDraft.fromDaySet(Self.kindergarten, glucoseUnit: .milligramsPerDeciliter)
        #expect(original.sensitivities.first?.value == 252)
        var draft = original
        Self.setting(&draft, .insulinSensitivity, at: 48600, to: 300)
        let payload = draft.payload(from: original, daySet: Self.target())
        #expect(payload["insulin-sensitivity-unit"] as? String == "mg/dL")
    }

    @Test("a set from Loop compares equal to itself after rounding")
    func roundingKeepsAnUntouchedSetEqual() {
        var set = Self.kindergarten
        set.insulinSensitivityMmol[0].value = 14.000000001
        set.basalRate[0].value = 0.15000000002
        let original = TherapySettingsDraft.fromDaySet(set, glucoseUnit: .millimolesPerLiter)
        #expect(original == Self.draft().withMaximumBasalRate(nil))
    }

    // MARK: - The shared evening and night

    @Test("the daytime of the set not in use can change")
    func daytimeChangesAreAllowed() {
        let original = Self.draft()
        var draft = original
        Self.setting(&draft, .carbRatio, at: 36000, to: 9)
        Self.setting(&draft, .carbRatio, at: 21600, to: 9.5)
        Self.setting(&draft, .basalRate, at: 39600, to: 0.2) // a new row at 11:00
        #expect(draft.sharedPartChanged(from: original, daySet: Self.target()).isEmpty)
        #expect(draft.daySetIssues(comparedTo: original, daySet: Self.target()).isEmpty)
    }

    @Test("a daytime value that ran on past 17:00 goes back to the shared value there")
    func theSharedEveningIsKept() throws {
        let original = Self.draft()
        var draft = original
        Self.setting(&draft, .basalRate, at: 39600, to: 0.2) // 11:00, ran on until 20:00
        Self.setting(&draft, .carbRatio, at: 48600, to: 17) // 13:30, ran on until 18:00
        let payload = draft.payload(from: original, daySet: Self.target())
        let basal = try #require(payload["basal-rate"] as? [[String: Any]])
        let basalRows = basal.map { [$0["start"] as? Int ?? -1: $0["value"] as? Double ?? -1] }
        #expect(basalRows == [[0: 0.15], [10800: 0.1], [39600: 0.2], [61200: 0.1], [72000: 0.25]])
        let ratios = try #require(payload["carb-ratio"] as? [[String: Any]])
        #expect(ratios.first { $0["start"] as? Int == 48600 }?["value"] as? Double == 17)
        #expect(ratios.first { $0["start"] as? Int == 61200 }?["value"] as? Double == 18)
        #expect(ratios.first { $0["start"] as? Int == 64800 }?["value"] as? Double == 16)

        // The set in use is sent as edited: there the evening is changed for both sets.
        let inUse = draft.payload(from: original, daySet: Self.target(active: true))
        let inUseBasal = try #require(inUse["basal-rate"] as? [[String: Any]])
        #expect(!inUseBasal.contains { $0["start"] as? Int == 61200 })
    }

    @Test("a row that changes nothing in effect sends nothing")
    func aRedundantRowSendsNothing() {
        let original = Self.draft()
        var draft = original
        Self.setting(&draft, .carbRatio, at: 39600, to: 10) // 11:00, the value already in effect
        #expect(draft.payload(from: original, daySet: Self.target()).isEmpty)
    }

    @Test("the evening and night of the set not in use can't change")
    func nightChangesAreRefused() {
        let original = Self.draft()

        var evening = original
        Self.setting(&evening, .carbRatio, at: 64800, to: 15)
        #expect(evening.sharedPartChanged(from: original, daySet: Self.target()) == [.carbRatio])

        var earlyMorning = original
        Self.setting(&earlyMorning, .insulinSensitivity, at: 18000, to: 13) // a new row at 05:00
        #expect(earlyMorning.sharedPartChanged(from: original, daySet: Self.target()) == [.insulinSensitivity])

        var removed = original
        removed.basalRates.removeAll { $0.start == 72000 }
        #expect(removed.sharedPartChanged(from: original, daySet: Self.target()) == [.basalRate])

        let issues = evening.daySetIssues(comparedTo: original, daySet: Self.target())
        #expect(issues.count == 1)
        #expect(issues.first?.severity == .blocking)
    }

    @Test("the set in use can change its evening and night: that reaches both sets")
    func theSetInUseCanChangeTheNight() {
        let original = Self.draft()
        var draft = original
        Self.setting(&draft, .carbRatio, at: 64800, to: 15)
        #expect(draft.daySetIssues(comparedTo: original, daySet: Self.target(active: true)).isEmpty)
    }

    // MARK: - What Loop shares

    private static let suggestion = #"{"current":10,"daypart":"Lunsj","endHour":12,"evidenceDays":8,"proposed":9,"reason":"Lunsj","setting":"carb_ratio","startHour":11,"state":"done","dayKind":"kindergarten","id":"carb_ratio|kindergarten|11-12|10|9","activatedAt":"2026-12-01T09:40:00Z"}"#

    @Test("a suggestion's id and when it was turned on are read")
    func readsTheSuggestionsIdAndActivation() throws {
        let suggestion = try LoopInsightDocument.decoder().decode(LoopInsightSuggestion.self, from: Data(Self.suggestion.utf8))
        #expect(suggestion.id == "carb_ratio|kindergarten|11-12|10|9")
        #expect(suggestion.activatedAt == ISO8601DateFormatter().date(from: "2026-12-01T09:40:00Z"))
        #expect(suggestion.isDone)
        #expect(!suggestion.isOpen)
    }

    @Test("a suggestion from an older Loop has no id, so no button")
    func olderSuggestionHasNoID() throws {
        let old = #"{"current":10,"daypart":"Lunsj","endHour":12,"evidenceDays":8,"proposed":9,"reason":"Lunsj","setting":"carb_ratio","startHour":11}"#
        let suggestion = try LoopInsightDocument.decoder().decode(LoopInsightSuggestion.self, from: Data(old.utf8))
        #expect(suggestion.id == nil)
        #expect(suggestion.activatedAt == nil)
        #expect(suggestion.isOpen)
    }

    @Test("the sets say whether Loop takes a change to one set, and the last activation is read")
    func readsRemoteEditAndTheLastActivation() throws {
        let json = #"""
        {"longTermText":{"summary":"x","created_at":"2026-12-01T06:00:00Z","suggestions":[\#(Self.suggestion)]},
         "dayProfiles":{"enabled":true,"active":"kindergarten","wanted":"kindergarten","planned":"kindergarten","forTomorrow":false,"remoteEdit":true,"dayStartHour":6,"dayEndHour":17,
           "kindergarten":{"carbRatio":[{"start":0,"value":10}],"insulinSensitivityMmol":[{"start":0,"value":15}],"basalRate":[{"start":0,"value":0.1}]},
           "home":{"carbRatio":[{"start":0,"value":12}],"insulinSensitivityMmol":[{"start":0,"value":15}],"basalRate":[{"start":0,"value":0.1}]}},
         "remoteActivation":{"target":"carb_ratio|kindergarten|11-12|10|9","action":"activate","ok":false,"message":"The setting has been changed since","date":"2026-12-01T09:41:00Z"}}
        """#
        let status = try LoopInsightDocument.decoder().decode(LoopInsightStatus.self, from: Data(json.utf8))
        let sets = try #require(status.dayProfiles)
        #expect(sets.remoteEdit == true)
        #expect(sets.canEditSets)
        #expect(sets.set("home")?.carbRatio.first?.value == 12)
        #expect(sets.set("other") == nil)
        let result = try #require(status.remoteActivation)
        #expect(result.target == "carb_ratio|kindergarten|11-12|10|9")
        #expect(result.action == "activate")
        #expect(!result.ok)
        #expect(result.message == "The setting has been changed since")
        #expect(status.longTermText?.suggestions?.first?.id == result.target)
    }

    @Test("sets from an older Loop can't be edited from here, and still read")
    func olderSetsCantBeEdited() throws {
        let json = #"{"dayProfiles":{"enabled":true,"active":"kindergarten","wanted":"kindergarten","planned":"kindergarten","forTomorrow":false}}"#
        let status = try LoopInsightDocument.decoder().decode(LoopInsightStatus.self, from: Data(json.utf8))
        let sets = try #require(status.dayProfiles)
        #expect(sets.remoteEdit == nil)
        #expect(!sets.canEditSets)
        #expect(status.remoteActivation == nil)
    }

    @Test("a broken activation result is left out, not the insight")
    func brokenActivationIsLeftOut() throws {
        let json = #"{"remoteActivation":{"target":1},"lastError":"none"}"#
        let status = try LoopInsightDocument.decoder().decode(LoopInsightStatus.self, from: Data(json.utf8))
        #expect(status.remoteActivation == nil)
        #expect(status.lastError == "none")
    }
}

private extension TherapySettingsDraft {
    func withMaximumBasalRate(_ value: Double?) -> TherapySettingsDraft {
        var copy = self
        copy.maximumBasalRate = value
        return copy
    }
}
