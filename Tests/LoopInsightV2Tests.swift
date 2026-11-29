// LoopFollow
// LoopInsightV2Tests.swift

import Foundation
@testable import LoopFollow
import Testing

/// The rebuilt insight as Loop uploads it (from Loop's own GlucoseInsightDocument encoder, made
/// in its test suite on 28 November 2026).
struct LoopInsightV2Tests {
    private static let uploaded = #"""
{"_id":"6c6f6f70696e736967687431","aiEnabled":true,"aiUsageToday":{"calls":0,"dollars":0},"created_at":"2026-01-01T00:00:00.000Z","insight":{"accuracy":{"comments":["Han var i bursdag"],"helpful":2,"lines":[{"count":4,"kind":"correctionHelps","right":3,"wrong":1}],"notHelpful":1},"ai":{"createdAt":"2026-11-19T06:00:00Z","deep":false,"headline":"Lunsjen ender høyt","highlights":[{"detail":"Over 10 ved mellommåltidet 8 av 8 dager.","title":"Lunsj","tone":"problem"}]},"analysis":{"bolusTiming":{"entries":24,"lateMeals":[],"withBolusAtEntry":24},"computedAt":"2026-11-19T05:00:00Z","days":21,"homeDays":0,"kindergartenDays":8,"nights":{"falling":0,"lowNights":0,"medianChangeMmol":0,"nights":8,"rising":0},"recommendations":[{"current":10,"daypart":"Lunsj","endHour":12,"evidenceDays":8,"proposed":8.5,"reason":"Lunsj på barnehagedager: over 10 ved neste måltid 8 av 8 dager (median 14,0), lavt 0 av 8.","setting":"carb_ratio","startHour":11}],"slots":[{"dayKind":"kindergarten","days":8,"endHighDays":0,"endsAtNextMeal":true,"firstHour":8,"lastHour":8,"lowDays":0,"medianCarbsGrams":20,"medianEndMmol":7,"medianGramsPerUnit":10,"medianPeakMmol":9,"medianStartMmol":6,"recentEnds":[7,7,7,7,7,7,7,7],"settingGramsPerUnit":10,"slotID":"kg-breakfast","slotName":"Frokost","timeLabel":"08:30"},{"dayKind":"kindergarten","days":8,"endHighDays":8,"endsAtNextMeal":true,"firstHour":11,"lastHour":11,"lowDays":0,"medianCarbsGrams":25,"medianEndMmol":14,"medianGramsPerUnit":16.699999999999999,"medianPeakMmol":14,"medianStartMmol":7,"recentEnds":[14,14,14,14,14,14,14,14],"settingGramsPerUnit":10,"slotID":"kg-lunch","slotName":"Lunsj","timeLabel":"11:00"},{"dayKind":"kindergarten","days":8,"endHighDays":0,"endsAtNextMeal":false,"firstHour":14,"lastHour":14,"lowDays":0,"medianCarbsGrams":12,"medianEndMmol":7,"medianGramsPerUnit":12,"medianPeakMmol":13.699999999999999,"medianStartMmol":14,"recentEnds":[7,7,7,7,7,7,7,7],"settingGramsPerUnit":10,"slotID":"kg-snack","slotName":"Mellommåltid","timeLabel":"14:00"}],"todayKind":"kindergarten","todayMeals":[{"automaticUnits":0,"bolusAtEntriesUnits":2,"bolusUnits":2,"carbsGrams":20,"date":"2026-11-18T07:30:00Z","dayKind":"kindergarten","end":"2026-11-18T10:00:00Z","endIsNextMeal":true,"endMmol":7,"foods":[],"lowestMmol":6.2999999999999998,"minutesAboveTen":0,"peakMmol":9,"slotID":"kg-breakfast","slotName":"Frokost","startMmol":6},{"automaticUnits":0,"bolusAtEntriesUnits":1.5,"bolusUnits":1.5,"carbsGrams":25,"date":"2026-11-18T10:00:00Z","dayKind":"kindergarten","end":"2026-11-18T13:00:00Z","endIsNextMeal":true,"endMmol":14,"foods":[],"lowestMmol":7.2999999999999998,"minutesAboveTen":125,"peakMmol":14,"slotID":"kg-lunch","slotName":"Lunsj","startMmol":7}]},"assessment":{"date":"2026-11-19T11:00:00Z","id":"assessment-1","kind":"correctionHelps","loopRecommendedUnits":0.40000000000000002,"lowestForecastMmol":8,"situation":{"carbsOnBoard":10,"change15":0.80000000000000004,"insulinOnBoard":1,"minuteOfDay":720,"mmol":13},"with":{"count":2,"lowestMedian":7,"median2h":8,"medianUnits":0.5,"over10":0,"under4":0},"without":{"count":6,"lowestMedian":7,"median2h":12.5,"over10":6,"under4":0}},"profile":{"dismissed":[],"kindergartenMeals":[{"id":"kg-breakfast","minuteOfDay":510,"name":"Frokost"},{"id":"kg-lunch","minuteOfDay":660,"name":"Lunsj"},{"id":"kg-snack","minuteOfDay":840,"name":"Mellommåltid"}],"kindergartenWeekdays":[2,3,4,5,6],"notes":[{"date":"2026-11-28T00:00:00Z","id":"bolus-at-entry","source":"family","text":"Bolusen gis når maten legges inn, rett før eller idet han begynner å spise. Spiser han mer, legges det til underveis, i samme måltid eller som et nytt måltid."}],"proposed":[{"date":"2026-11-19T03:00:00Z","id":"learned-1","source":"learned","text":"På barnehagedager er han ofte over 10 kl. 14."}]},"today":{"computedAt":"2026-11-19T05:00:00Z","dayparts":[],"hoursAboveTen":0,"lowEpisodeStarts":[],"meals":[],"soFar":{"automaticUnits":0,"bolusUnits":0,"carbsGrams":0},"usualSoFar":{"automaticUnits":0,"bolusUnits":0,"carbsGrams":0}}},"type":"loopInsight","uploadedAt":"2026-11-19T11:05:00Z","version":1}
"""#

    private static func object() throws -> [String: Any] {
        try #require(JSONSerialization.jsonObject(with: Data(uploaded.utf8)) as? [String: Any])
    }

    @Test("the patterns, now, the AI's points and the profile are read")
    func readsTheRebuiltInsight() throws {
        let document = try #require(LoopInsightDocument.find(in: [try Self.object()]))
        let insight = document.insight
        let analysis = try #require(insight.analysis)
        #expect(analysis.kindergartenDays == 8)
        let lunch = try #require(analysis.slots.first { $0.slotID == "kg-lunch" })
        #expect(lunch.isKindergarten)
        #expect(lunch.endHighDays == 8)
        #expect(lunch.endsAtNextMeal)
        #expect(analysis.recommendations.first?.proposed == 8.5)
        #expect(analysis.recommendations.first?.startHour == 11)
        #expect(analysis.todayMeals.count == 2)

        let assessment = try #require(insight.assessment)
        #expect(assessment.id == "assessment-1")
        #expect(assessment.kind == "correctionHelps")
        #expect(assessment.without?.over10 == 6)
        #expect(assessment.with?.medianUnits == 0.5)
        #expect(LoopInsightNowText.title(assessment.kind) == String(localized: "A correction has helped before", table: "LoopInsight"))

        #expect(insight.ai?.headline == "Lunsjen ender høyt")
        #expect(insight.ai?.highlights.first?.tone == "problem")
        #expect(insight.accuracy?.lines.first?.right == 3)
        #expect(insight.profile?.proposed.first?.id == "learned-1")
        #expect(insight.profile?.kindergartenMeals.count == 3)
        #expect(insight.profile?.notes.first?.text.hasPrefix("Bolusen gis") == true)
    }

    @Test("a new part this app can't read is left out, not the insight")
    func aBrokenPartIsLeftOut() throws {
        var object = try Self.object()
        var insight = try #require(object["insight"] as? [String: Any])
        insight["assessment"] = ["kind": 42]
        var analysis = try #require(insight["analysis"] as? [String: Any])
        var slots = try #require(analysis["slots"] as? [[String: Any]])
        slots[0]["days"] = "many"
        analysis["slots"] = slots
        insight["analysis"] = analysis
        object["insight"] = insight
        let document = try #require(LoopInsightDocument.find(in: [object]))
        #expect(document.insight.assessment == nil)
        #expect(document.insight.analysis?.slots.count == 2)
        #expect(document.insight.ai != nil)
        #expect(document.insight.today != nil)
    }

    @Test("the cached document keeps the new parts")
    func theCacheKeepsTheNewParts() throws {
        let document = try #require(LoopInsightDocument.find(in: [try Self.object()]))
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoded = try LoopInsightDocument.decoder().decode(LoopInsightDocument.self, from: encoder.encode(document))
        #expect(decoded == document)
    }
    /// The two sets as Loop shares them (Loop's `DayProfilesShared`, 29 November 2026).
    private static let dayProfiles = #"""
{"enabled":true,"active":"kindergarten","wanted":"home","planned":"kindergarten","chosen":"home","forTomorrow":false,"lastError":"Pod not reachable","kindergarten":{"carbRatio":[{"start":0,"value":10},{"start":39600,"value":8},{"start":50400,"value":10}],"insulinSensitivityMmol":[{"start":0,"value":15}],"basalRate":[{"start":0,"value":0.1}]},"home":{"carbRatio":[{"start":0,"value":10}],"insulinSensitivityMmol":[{"start":0,"value":15}],"basalRate":[{"start":0,"value":0.1}]},"dayStartHour":6,"dayEndHour":17}
"""#

    @Test("the kindergarten and home sets are read, and each suggestion's set")
    func readsTheDaySets() throws {
        var object = try Self.object()
        var insight = try #require(object["insight"] as? [String: Any])
        insight["dayProfiles"] = try JSONSerialization.jsonObject(with: Data(Self.dayProfiles.utf8))
        var analysis = try #require(insight["analysis"] as? [String: Any])
        var recommendations = try #require(analysis["recommendations"] as? [[String: Any]])
        recommendations[0]["dayKind"] = "kindergarten"
        analysis["recommendations"] = recommendations
        insight["analysis"] = analysis
        object["insight"] = insight

        let document = try #require(LoopInsightDocument.find(in: [object]))
        let sets = try #require(document.insight.dayProfiles)
        #expect(sets.enabled)
        #expect(sets.active == "kindergarten")
        #expect(sets.chosen == "home")
        #expect(sets.lastError == "Pod not reachable")
        #expect(document.insight.analysis?.recommendations.first?.dayKind == "kindergarten")

        let kindergarten = try #require(sets.kindergarten)
        let home = try #require(sets.home)
        let rows = LoopInsightDayProfiles.rows(kindergarten.carbRatio, home.carbRatio)
        let expected: [LoopInsightDayProfiles.Row] = [
            LoopInsightDayProfiles.Row(start: 21600, end: 39600, kindergarten: 10, home: 10),
            LoopInsightDayProfiles.Row(start: 39600, end: 50400, kindergarten: 8, home: 10),
            LoopInsightDayProfiles.Row(start: 50400, end: 61200, kindergarten: 10, home: 10),
        ]
        #expect(rows == expected)
    }

    @Test("an insight without the sets still reads")
    func readsWithoutTheDaySets() throws {
        let document = try #require(LoopInsightDocument.find(in: [try Self.object()]))
        #expect(document.insight.dayProfiles == nil)
        #expect(document.insight.analysis?.recommendations.first?.dayKind == nil)
    }
}
