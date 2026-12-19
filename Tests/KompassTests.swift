// LoopFollow
// KompassTests.swift

import Foundation
@testable import LoopFollow
import Testing

/// Kompass (18 December 2026): the insight made again as one assessment by one AI. The files
/// under test are the same in Loop and LoopFollow.
struct KompassTests {
    private static let t0 = Date(timeIntervalSince1970: 1_797_580_800) // 18 December 2026 08:00 UTC

    private static var oslo: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Oslo")!
        return calendar
    }

    private static func answer(correction: Double = 0.2, patterns: String = "", packages: String = "") -> String {
        """
        {
          "now": {
            "level": "watch", "headline": "Stiger etter frokost",
            "why": [{"kind": "meal", "label": "Skive kl. 08:21", "detail": "Brød går raskt inn."}],
            "ahead": [{"minutes": 120, "low": 6, "high": 16}, {"minutes": 30, "low": 18.5, "high": 12.5}, {"minutes": 600, "low": 5, "high": 9}],
            "ahead_text": "Snur snart.", "advice": "Ingenting å gjøre nå.", "correction_units": \(correction),
            "explanation": "Stigningen bremser."
          },
          "summary": "Det går greit. Kveldene er det vanskeligste.",
          "patterns": [\(patterns)],
          "settings": {
            "verdict": "Bør få stå i ro til søndag.",
            "interplay": "Karbofaktoren er nylig svekket.",
            "lanes": [
              {"key": "basal", "segments": [{"from_hour": 0, "to_hour": 24, "state": "stable", "note": ""}]},
              {"key": "carb_ratio", "segments": [{"from_hour": 6, "to_hour": 13, "state": "weak", "note": "Topp etter frokost"}, {"from_hour": 10, "to_hour": 30, "state": "unsure", "note": ""}]}
            ],
            "others": [],
            "packages": [\(packages)]
          }
        }
        """
    }

    private static func pattern(_ id: String) -> String {
        """
        {"id": "\(id)", "title": "Høy topp etter frokost", "tone": "high", "horizon": "weeks", "state": "steady",
         "when": "kl. 08–10", "count": "6 av 10", "cause": "Brød og melk går raskt inn.", "explanation": "Han går til 15.",
         "settings": ["carb_ratio", "noe-annet"], "foods": ["Skive"], "dates": ["2026-12-17", "i går"], "from_hour": 7, "to_hour": 12}
        """
    }

    private static func document(createdAt: Date, readingAt: Date) throws -> KompassDocument {
        try KompassBrain.document(fromJSON: answer(), reading: KompassReading(date: readingAt, mmol: 9.4), memory: KompassMemory(), model: "test", by: "Loop", now: createdAt)
    }

    // MARK: When a new assessment is due

    @Test("Opening the page again within five minutes shows the same assessment, also with a new reading")
    func standsForFiveMinutes() throws {
        let document = try Self.document(createdAt: Self.t0, readingAt: Self.t0.addingTimeInterval(-120))
        #expect(document.stands(latestReading: Self.t0.addingTimeInterval(100), now: Self.t0.addingTimeInterval(120)))
    }

    @Test("After five minutes a newer reading asks for a new assessment")
    func newAfterFiveMinutesAndAReading() throws {
        let document = try Self.document(createdAt: Self.t0, readingAt: Self.t0.addingTimeInterval(-120))
        #expect(!document.stands(latestReading: Self.t0.addingTimeInterval(180), now: Self.t0.addingTimeInterval(420)))
    }

    @Test("Without a newer reading it stands a little longer, but not for good")
    func withoutReadings() throws {
        let reading = Self.t0.addingTimeInterval(-120)
        let document = try Self.document(createdAt: Self.t0, readingAt: reading)
        #expect(document.stands(latestReading: reading, now: Self.t0.addingTimeInterval(420)))
        #expect(!document.stands(latestReading: reading, now: Self.t0.addingTimeInterval(960)))
    }

    // MARK: Reading the AI's answer

    @Test("What can't be right in the answer is put right")
    func answerIsPutRight() throws {
        let document = try KompassBrain.document(fromJSON: Self.answer(correction: 1.23), reading: KompassReading(date: Self.t0, mmol: 9.4), memory: KompassMemory(), model: "test", by: "Loop", now: Self.t0)
        // Never more than half a unit, whatever the model writes.
        #expect(document.now.correctionUnits == 0.5)
        // In time order, low under high, nothing past four hours.
        #expect(document.now.ahead.map(\.minutes) == [30, 120])
        #expect(document.now.ahead[0].low == 12.5)
        #expect(document.now.ahead[0].high == 18.5)
        // Always the five lanes, each covering the whole day.
        #expect(document.settings.lanes.map(\.key) == ["basal", "carb_ratio", "sensitivity", "target", "high_watch"])
        for lane in document.settings.lanes {
            #expect(lane.segments.first?.fromHour == 0)
            #expect(lane.segments.last?.toHour == 24)
            for (before, after) in zip(lane.segments, lane.segments.dropFirst()) {
                #expect(before.toHour == after.fromHour)
            }
        }
        let carbRatio = document.settings.lanes[1].segments
        #expect(carbRatio.map(\.state) == [.unsure, .weak, .unsure])
        #expect(carbRatio.map(\.toHour) == [6, 13, 24])
        #expect(document.settings.lanes[2].segments == [.init(fromHour: 0, toHour: 24, state: .unsure, note: "")])
    }

    @Test("A correction is rounded to what the pod can give")
    func correctionInPodSteps() throws {
        let document = try KompassBrain.document(fromJSON: Self.answer(correction: 0.13), reading: KompassReading(date: Self.t0, mmol: 12), memory: KompassMemory(), model: "test", by: "Loop", now: Self.t0)
        #expect(abs(document.now.correctionUnits - 0.15) < 0.0001)
    }

    @Test("A pattern the family has removed does not come back, and nothing is built on it")
    func removedPatternStaysAway() throws {
        var memory = KompassMemory()
        memory.patternNotes = [.init(patternID: "frokost-topp", patternTitle: "Høy topp etter frokost", patternCause: "Brød", kind: .removed, text: "Han var syk", date: Self.t0, by: "Loop")]
        let package = """
        {"id": "frokost", "title": "Mer til frokost", "why": "Topp etter frokost", "explanation": "…", "pattern_ids": ["FROKOST-TOPP", "kveld"],
         "changes": [{"setting": "carb_ratio", "set": "both", "start_hour": 6, "end_hour": 13, "from": 25, "to": 22, "from_high": 0, "to_high": 0, "why": "Topp", "explain": "Litt mer insulin til frokost."},
                     {"setting": "ukjent", "set": "both", "start_hour": 0, "end_hour": 24, "from": 1, "to": 2, "from_high": 0, "to_high": 0, "why": "", "explain": ""}]}
        """
        let json = Self.answer(patterns: Self.pattern("Frokost-Topp") + "," + Self.pattern("kveld"), packages: package)
        let document = try KompassBrain.document(fromJSON: json, reading: KompassReading(date: Self.t0, mmol: 9.4), memory: memory, model: "test", by: "Loop", now: Self.t0)
        #expect(document.patterns.map(\.id) == ["kveld"])
        #expect(document.patterns[0].settings == ["carb_ratio"])
        #expect(document.patterns[0].dates == ["2026-12-17"])
        #expect(document.settings.packages.count == 1)
        #expect(document.settings.packages[0].patternIDs == ["kveld"])
        #expect(document.settings.packages[0].changes.count == 1)
        #expect(document.settings.packages[0].changes[0].setting == .carbRatio)
    }

    @Test("An answer without a headline is no assessment")
    func emptyAnswerIsRefused() {
        let json = Self.answer().replacingOccurrences(of: "Stiger etter frokost", with: " ")
        #expect(throws: (any Error).self) {
            try KompassBrain.document(fromJSON: json, reading: KompassReading(date: Self.t0, mmol: 9.4), memory: KompassMemory(), model: "test", by: "Loop", now: Self.t0)
        }
    }

    @Test("The assessment and the memory come back from Nightscout as they went in")
    func roundTrip() throws {
        var document = try Self.document(createdAt: Self.t0, readingAt: Self.t0.addingTimeInterval(-120))
        document.cost = 0.18
        let back = try #require(KompassDocument(json: document.json()))
        #expect(back == document)

        var memory = KompassMemory()
        memory.facts = [.init(text: "Han får bolus idet han spiser.", date: Self.t0)]
        memory.kindergartenWeekdays = [2, 3, 4]
        memory.updatedAt = Self.t0
        memory.migrated = true
        #expect(try KompassMemory(json: memory.json()) == memory)
    }

    @Test("The notes from the old insight are brought over once")
    func oldNotes() {
        let notes: [[String: Any]] = [["id": "a", "text": "Sover kl. 11–13 i barnehagen.", "source": "family", "date": "2026-12-01T10:00:00Z"], ["id": "b", "text": ""]]
        let profile: [String: Any] = ["kindergartenWeekdays": [2, 3, 4, 5], "notes": notes]
        let old: [String: Any] = ["type": "loopInsight", "insight": ["profile": profile] as [String: Any]]
        let found = KompassMemory.factsFromOldInsight(old)
        #expect(found.facts.map(\.text) == ["Sover kl. 11–13 i barnehagen."])
        #expect(found.facts.first?.id == "a")
        #expect(found.weekdays == [2, 3, 4, 5])
    }

    // MARK: Reading Nightscout

    @Test("Notes and remote commands never reach the AI: they can hold one-time codes")
    func secretsAreSkipped() {
        for type in ["Note", "Remote Command", "AI Bolus Suggestion", "Insight Feedback", "Alert Settings"] {
            let treatment: [String: Any] = ["eventType": type, "created_at": "2026-12-18T08:00:00Z", "notes": "otp 123456", "carbs": 20, "insulin": 1]
            #expect(KompassParsing.event(treatment) == nil)
        }
    }

    @Test("Food, boluses and Loop's own boluses are read apart")
    func treatments() throws {
        let carbs = try #require(KompassParsing.event(["eventType": "Carb Correction", "created_at": "2026-12-18T08:00:00Z", "carbs": 29, "foodType": " 🥪 Skive ", "absorptionTime": 180]))
        #expect(carbs.kind == .carbs)
        #expect(carbs.food == "🥪 Skive")
        let auto = try #require(KompassParsing.event(["eventType": "Correction Bolus", "timestamp": "2026-12-18T08:05:00Z", "insulin": 0.1, "automatic": true]))
        #expect(auto.kind == .bolus)
        #expect(auto.automatic)
        let hand = try #require(KompassParsing.event(["eventType": "Correction Bolus", "timestamp": "2026-12-18T08:05:00Z", "insulin": 0.4]))
        #expect(!hand.automatic)
        #expect(KompassParsing.unique([hand, hand, auto]).count == 2)
    }

    @Test("A schedule saved with the same values is no change")
    func settingsChanges() {
        func schedule(_ values: [(Double, Double)]) -> [[String: Any]] {
            values.map { ["start": $0.0, "value": $0.1] }
        }
        // The same values in fewer stretches.
        let merged: [String: Any] = [
            "date": "2026-12-16T11:00:00Z",
            "changed": ["carbRatio"],
            "before": ["carbRatio": schedule([(0, 18), (21600, 18)])] as [String: Any],
            "after": ["carbRatio": schedule([(0, 18)])] as [String: Any],
        ]
        let real: [String: Any] = [
            "date": "2026-12-17T08:12:00Z",
            "changed": ["carbRatio", "insulinSensitivity"],
            "before": ["carbRatio": schedule([(0, 18)]), "insulinSensitivity": schedule([(0, 252.25)])] as [String: Any],
            "after": ["carbRatio": schedule([(0, 25)]), "insulinSensitivity": schedule([(0, 180.18)])] as [String: Any],
        ]
        let history: [String: Any] = ["entries": [merged, real]]
        let changes = KompassParsing.changes(history, since: Self.t0.addingTimeInterval(-21 * 86400))
        #expect(changes.map(\.text) == ["Karbofaktor fra kl. 00:00 18,0 → 25,0; Insulinfølsomhet (ISF) fra kl. 00:00 14,0 → 10,0"])
        let before = KompassParsing.schedulesBefore(history, since: Self.t0.addingTimeInterval(-7 * 86400))
        #expect(before == ["Karbofaktor: fra 00:00 18,0, fra 06:00 18,0", "Insulinfølsomhet (ISF): fra 00:00 14,0"])
    }

    // MARK: The journal

    private static func history() -> KompassHistory {
        var history = KompassHistory()
        // Three hours of readings, every five minutes, rising after the meal.
        var readings: [KompassReading] = []
        for step in 0 ... 36 {
            let date = t0.addingTimeInterval(TimeInterval((step - 36) * 300))
            let rise: Double = step < 24 ? 0 : Double(step - 24) * 0.5
            readings.append(KompassReading(date: date, mmol: 6 + rise))
        }
        history.readings = readings
        let meal = t0.addingTimeInterval(-3600)
        history.events = [
            KompassEvent(date: meal, kind: .carbs, carbs: 29, food: "🥪 Skive"),
            KompassEvent(date: meal.addingTimeInterval(12 * 60), kind: .bolus, insulin: 1.2),
            KompassEvent(date: meal.addingTimeInterval(40 * 60), kind: .bolus, insulin: 0.15, automatic: true),
        ]
        return history
    }

    @Test("The journal holds what the family has said, and when the insulin came compared with the food")
    func journal() {
        var memory = KompassMemory()
        memory.facts = [.init(text: "Han får bolus idet han spiser.", date: Self.t0)]
        memory.patternNotes = [
            .init(patternID: "kveld", patternTitle: "Høye kvelder", patternCause: "Sen middag", kind: .removed, text: "Han var syk", date: Self.t0, by: "Loop"),
            .init(patternID: "frokost", patternTitle: "Topp etter frokost", patternCause: "Brød", kind: .info, text: "Han får havregrøt nå", date: Self.t0, by: "LoopFollow"),
        ]
        let text = KompassJournal(history: Self.history(), memory: memory, previous: nil, now: Self.t0, calendar: Self.oslo).text()
        #expect(text.contains("- Han får bolus idet han spiser."))
        #expect(text.contains("FJERNET"))
        #expect(text.contains("«Han var syk»"))
        #expect(text.contains("TILLEGGSINFO"))
        #expect(text.contains("«Han får havregrøt nå»"))
        // The bolus came twelve minutes after the food was entered; Loop's own came after half an hour.
        #expect(text.contains("29 g · 1,20 E (+12 min) + auto 0,00 / 0,15 E"))
        #expect(text.contains("Siste måling: 12,0"))
        // What stays the same comes first, what changes with every reading last.
        let about = text.range(of: "OM WALTER")
        let last = text.range(of: "SISTE 6 TIMER")
        #expect(about != nil && last != nil && about!.lowerBound < last!.lowerBound)
    }

    @Test("The AI is never told what Loop forecasts")
    func noLoopForecast() {
        let text = KompassJournal(history: Self.history(), memory: KompassMemory(), previous: nil, now: Self.t0, calendar: Self.oslo).text().lowercased()
        #expect(!text.contains("prognose"))
        #expect(!text.contains("loop venter"))
        #expect(KompassBrain.system().contains("Du får ikke Loops prognose"))
    }

    @Test("The same doctor next time: the last assessment is in the journal")
    func previousAssessment() throws {
        let json = Self.answer(patterns: Self.pattern("frokost-topp"))
        let previous = try KompassBrain.document(fromJSON: json, reading: KompassReading(date: Self.t0.addingTimeInterval(-600), mmol: 9.4), memory: KompassMemory(), model: "test", by: "LoopFollow", now: Self.t0.addingTimeInterval(-600))
        let text = KompassJournal(history: Self.history(), memory: KompassMemory(), previous: previous, now: Self.t0, calendar: Self.oslo).text()
        #expect(text.contains("DIN FORRIGE VURDERING"))
        #expect(text.contains("mønster frokost-topp: Høy topp etter frokost"))
        #expect(text.contains("Bør få stå i ro til søndag."))
    }

    @Test("Insulin still to act falls from all of it to none over its six hours")
    func insulinLeft() {
        let journal = KompassJournal(history: KompassHistory(), memory: KompassMemory(), previous: nil, now: Self.t0)
        #expect(journal.insulinLeft(after: 0) == 1)
        #expect(journal.insulinLeft(after: 7 * 3600) == 0)
        let hour = journal.insulinLeft(after: 3600)
        let three = journal.insulinLeft(after: 3 * 3600)
        #expect(hour > three && hour < 1 && three > 0)
    }

    // MARK: The request

    @Test("One question holds every part of the page, with the shape in the instructions")
    func oneRequest() throws {
        let request = KompassBrain.request(journal: "JOURNAL", model: "claude-opus-5-5")
        let output = try #require(request["output_config"] as? [String: Any])
        // The whole page as a structured output schema is refused by the API ("The compiled
        // grammar is too large"), so no schema is sent for the assessment.
        #expect(output["format"] == nil)
        #expect(output["effort"] as? String == "medium")
        let system = try #require((request["system"] as? [[String: Any]])?.first?["text"] as? String)
        #expect(system.contains("Svar med bare JSON-objektet"))
        for field in ["\"now\"", "\"summary\"", "\"patterns\"", "\"settings\"", "\"lanes\"", "\"packages\"", "\"correction_units\"", "\"from_hour\"", "\"high_watch\""] {
            #expect(system.contains(field), "\(field) is missing from the shape")
        }
        // Thinking is the model's own to decide on Opus 5.5: no thinking parameter, no sampling.
        #expect(request["thinking"] == nil)
        #expect(request["temperature"] == nil)
    }

    @Test("A schema the API refuses is taken out and written into the instructions")
    func schemaRefusal() throws {
        #expect(KompassBrain.isSchemaRefusal("The compiled grammar is too large, which would cause performance issues. Simplify your tool schemas or reduce the number of strict tools."))
        #expect(KompassBrain.isSchemaRefusal("Schema is too complex for compilation."))
        #expect(!KompassBrain.isSchemaRefusal("Overloaded"))

        let body: [String: Any] = [
            "max_tokens": 16000,
            "system": [["type": "text", "text": "SYSTEM"]],
            "messages": [["role": "user", "content": "Hei"]],
            "output_config": ["effort": "medium", "format": ["type": "json_schema", "schema": InsightChat.schema] as [String: Any]] as [String: Any],
        ]
        let plain = try #require(KompassBrain.withoutFormat(body))
        let output = try #require(plain["output_config"] as? [String: Any])
        #expect(output["format"] == nil)
        #expect(output["effort"] as? String == "medium")
        let system = try #require(plain["system"] as? [[String: Any]])
        #expect(system.count == 2)
        #expect(system.first?["text"] as? String == "SYSTEM")
        #expect((system.last?["text"] as? String)?.contains("\"proposals\"") == true)
        // Nothing more to take away the second time, so it can't go in a circle.
        #expect(KompassBrain.withoutFormat(plain) == nil)
    }

    @Test("An answer in a code block, with fields missing or of the wrong kind, is still read")
    func forgivingReading() throws {
        let json = """
        Her er vurderingen:
        ```json
        {
          "now": {
            "level": "Watch", "headline": "Stiger etter frokost",
            "why": [{"kind": "Meal", "label": "Skive kl. 08:21", "detail": "Brød går raskt inn."}, {"kind": "other"}, "tull"],
            "ahead": [{"minutes": 30.0, "low": "7,5", "high": 11}, {"minutes": "60", "low": 7, "high": 12}],
            "advice": "Ingenting å gjøre nå.", "correction_units": "0.1"
          },
          "summary": "Det går greit.",
          "patterns": [
            {"id": "Frokost-Topp", "title": "Høy topp etter frokost", "tone": "HIGH", "horizon": "Days", "settings": ["Carb_Ratio"], "dates": ["2026-12-17"], "from_hour": 7, "to_hour": 12.5},
            "ikke et mønster"
          ],
          "settings": {
            "verdict": "Bør få stå i ro.",
            "lanes": [{"key": "Basal", "segments": [{"from_hour": 0, "to_hour": 24.0, "state": "Stable"}]}],
            "packages": [{"id": "p1", "title": "Mer til frokost", "changes": [
              {"setting": "carb_ratio", "set": "both", "start_hour": 6, "end_hour": 10, "from": 20, "to": 18, "why": "Topp etter frokost"},
              {"setting": "carb_ratio"}
            ]}]
          }
        }
        ```
        """
        let document = try KompassBrain.document(fromJSON: json, reading: KompassReading(date: Self.t0, mmol: 9.4), memory: KompassMemory(), model: "test", by: "Loop", now: Self.t0)
        #expect(document.now.level == .watch)
        #expect(document.now.why.map(\.kind) == ["meal"])
        #expect(document.now.ahead.map(\.minutes) == [30, 60])
        #expect(document.now.ahead.first?.low == 7.5)
        #expect(abs(document.now.correctionUnits - 0.1) < 0.001)
        #expect(document.now.aheadText == "")
        #expect(document.patterns.map(\.id) == ["frokost-topp"])
        #expect(document.patterns.first?.tone == .high)
        #expect(document.patterns.first?.horizon == "days")
        #expect(document.patterns.first?.settings == ["carb_ratio"])
        #expect(document.patterns.first?.toHour == 12.5)
        #expect(document.settings.lanes.count == 5)
        #expect(document.settings.lanes.first?.segments.map(\.state) == [.stable])
        #expect(document.settings.packages.first?.changes.count == 1)
    }

    @Test("An answer without the page's main parts is not shown")
    func unreadableAnswer() {
        for json in ["Beklager, jeg kan ikke svare.", "{\"summary\": \"Bare dette.\"}", "{\"now\": {\"headline\": \"\"}, \"summary\": \"x\", \"settings\": {}}"] {
            #expect(throws: KompassBrain.Failure.self) {
                try KompassBrain.document(fromJSON: json, reading: KompassReading(date: Self.t0, mmol: 9.4), memory: KompassMemory(), model: "test", by: "Loop", now: Self.t0)
            }
        }
    }

    // MARK: 19 December 2026: Julia's four points

    @Test("Food or insulin entered after an assessment was asked for ends it at once")
    func actionEndsAssessment() throws {
        var document = try Self.document(createdAt: Self.t0, readingAt: Self.t0.addingTimeInterval(-60))
        document.seconds = 100
        // Entered while the AI worked: it did not see it.
        #expect(!document.stands(latestReading: Self.t0, latestAction: Self.t0.addingTimeInterval(-40), now: Self.t0.addingTimeInterval(60)))
        // Entered well before it was asked: it saw it.
        #expect(document.stands(latestReading: Self.t0, latestAction: Self.t0.addingTimeInterval(-600), now: Self.t0.addingTimeInterval(60)))
        #expect(document.age(now: Self.t0.addingTimeInterval(2 * 3600 + 600)) == "2 t 10 min")
    }

    @Test("All pasta is one kind of food, whatever it is called")
    func kinds() {
        #expect(KompassJournal.kind(of: "🍝 30 penne pasta i tomatsaus") == "pasta")
        #expect(KompassJournal.kind(of: "🍝 Pasta med kjøttdeig") == "pasta")
        #expect(KompassJournal.kind(of: "Spagetti") == "pasta")
        #expect(KompassJournal.kind(of: "🥪 Skive") == "brød")
        #expect(KompassJournal.kind(of: "🍯 Teskje honning") == "teskje honning")
    }

    /// Four pasta dinners that drop him after 1,5 t and lift him after 5 t, and one tonight.
    private static func pastaHistory() -> KompassHistory {
        var history = KompassHistory()
        let names = ["🍝 30 penne pasta i tomatsaus", "🍝 Penne pasta", "🍝 Pasta med kjøttdeig", "Spagetti"]
        var readings: [KompassReading] = []
        var events: [KompassEvent] = []
        for back in 1 ... 4 {
            let dinner = t0.addingTimeInterval(-Double(back) * 2 * 86400 + 10 * 3600)
            events.append(KompassEvent(date: dinner, kind: .carbs, carbs: 25, food: names[back - 1], absorptionMinutes: 240))
            events.append(KompassEvent(date: dinner.addingTimeInterval(120), kind: .bolus, insulin: 0.6))
            for step in -12 ... 84 {
                let minutes = Double(step * 5)
                let mmol: Double = minutes < 0 ? 8 : minutes <= 90 ? 8 - minutes / 90 * 4.5 : minutes <= 300 ? 3.5 + (minutes - 90) / 210 * 10 : 13.5
                readings.append(KompassReading(date: dinner.addingTimeInterval(minutes * 60), mmol: mmol))
            }
        }
        let tonight = t0.addingTimeInterval(-50 * 60)
        events.append(KompassEvent(date: tonight, kind: .carbs, carbs: 25, food: "🍝 Penne pasta", absorptionMinutes: 240))
        events.append(KompassEvent(date: t0.addingTimeInterval(-8 * 60), kind: .carbs, carbs: 6, food: "🍏 Smoothie", absorptionMinutes: 30))
        for step in 0 ... 24 {
            readings.append(KompassReading(date: t0.addingTimeInterval(Double(step - 24) * 300), mmol: 7 - Double(step) * 0.15))
        }
        history.readings = readings.sorted { $0.date < $1.date }
        history.events = events.sorted { $0.date < $1.date }
        return history
    }

    @Test("Pasta in the last hours brings the earlier pasta dinners, over six hours")
    func similarMeals() {
        let journal = KompassJournal(history: Self.pastaHistory(), memory: KompassMemory(), previous: nil, now: Self.t0, calendar: Self.oslo)
        let similar = journal.similarMeals().joined(separator: "\n")
        #expect(similar.contains("LIGNENDE MÅLTIDER"))
        #expect(similar.contains("pasta, spist nå"))
        #expect(similar.components(separatedBy: "\n- ").count == 5)
        #expect(similar.contains("laveste første 2,5 t 3,5 etter 90 min"))
        #expect(similar.contains("høyeste 2,5–6 t 13,5"))
        let habits = journal.habits().joined(separator: "\n")
        #expect(habits.contains("- pasta ("))
        #expect(habits.contains("· 4 ·"))
    }

    @Test("Fast carbs just given are said plainly, so it does not ask for them again")
    func fastCarbsGiven() {
        let text = KompassJournal(history: Self.pastaHistory(), memory: KompassMemory(), previous: nil, now: Self.t0, calendar: Self.oslo).text()
        #expect(text.contains("RASKE KARBO GITT SISTE 30 MIN: 6 g"))
        #expect(text.contains("8 min siden) 🍏 Smoothie 6 g, rask"))
        #expect(KompassBrain.system().contains("Da ber du aldri om å gi raske karbo igjen"))
        #expect(KompassBrain.system().contains("240 og 300 minutter"))
    }

    @Test("A passing failure is tried again, and said in plain words")
    func passingFailures() {
        #expect(KompassBrain.isPassing(KompassBrain.Failure.busy("Overloaded")))
        #expect(KompassBrain.isPassing(URLError(.timedOut)))
        #expect(!KompassBrain.isPassing(KompassBrain.Failure.noKey))
        #expect(!KompassBrain.isPassing(URLError(.cancelled)))
        #expect(KompassBrain.plainMessage(URLError(.cancelled)).contains("avbrutt"))
    }

    @Test("Expectations up to six hours ahead are kept")
    func sixHoursAhead() throws {
        let json = Self.answer().replacingOccurrences(of: #"{"minutes": 600, "low": 5, "high": 9}"#, with: #"{"minutes": 300, "low": 9, "high": 15}"#)
        let document = try KompassBrain.document(fromJSON: json, reading: KompassReading(date: Self.t0, mmol: 9.4), memory: KompassMemory(), model: "test", by: "Loop", now: Self.t0)
        #expect(document.now.ahead.map(\.minutes) == [30, 120, 300])
    }
}
