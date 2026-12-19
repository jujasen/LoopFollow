// LoopFollow
// AILiveTests.swift

import Foundation
@testable import LoopFollow
import Testing

/// The test key, given to the test process as `TEST_RUNNER_ANTHROPIC_TEST_KEY`; nil without it.
enum AITestKey {
    static var value: String? {
        let key = ProcessInfo.processInfo.environment["ANTHROPIC_TEST_KEY"]?.trimmingCharacters(in: .whitespacesAndNewlines)
        return key?.isEmpty == false ? key : nil
    }
}

/// The AI features against the real Claude API, the way the app sends them. A schema the API
/// won't take, a model that is gone, or an answer the app can't read fails here instead of on a
/// phone (Kompass reached Walter's phone on 18 December 2026 with "The compiled grammar is too
/// large", which no test without the API could see).
///
/// Off unless a test key is given, so the ordinary test run stays free and works offline. Run
/// with the key from `~/.config/loop-test/anthropic-key` (about 2–4 kr a run):
///
///     Scripts/ai-live-test.sh
///
/// The data is made up: nothing of Walter's is sent from a test.
@Suite(.serialized, .enabled(if: AITestKey.value != nil, "No ANTHROPIC_TEST_KEY: the AI is not tried for real."))
struct AILiveTests {
    static var key: String? { AITestKey.value }

    private static var oslo: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Oslo")!
        return calendar
    }

    /// Fourteen made-up days: three meals a day with a bolus each, a rise after dinner most
    /// evenings, and Loop's own small doses.
    static func history(now: Date) -> KompassHistory {
        var history = KompassHistory()
        let calendar = oslo
        let start = calendar.startOfDay(for: now.addingTimeInterval(-14 * 86400))
        var readings: [KompassReading] = []
        var date = start
        while date <= now {
            let hour = Double(calendar.component(.hour, from: date)) + Double(calendar.component(.minute, from: date)) / 60
            let day = calendar.component(.day, from: date)
            var mmol = 6.5 + sin(hour / 24 * 2 * .pi) * 0.8
            if hour >= 8, hour < 10 { mmol += (hour - 8) * 2.2 }
            if hour >= 10, hour < 12 { mmol += max(0, 4.4 - (hour - 10) * 2.2) }
            if hour >= 18, hour < 23, day % 3 != 0 { mmol += min(5, (hour - 18) * 2.4) * (hour < 21 ? 1 : max(0, (23 - hour) / 2)) }
            readings.append(KompassReading(date: date, mmol: (mmol * 10).rounded() / 10))
            date = date.addingTimeInterval(300)
        }
        history.readings = readings

        var events: [KompassEvent] = []
        var day = start
        while day < now {
            for (hour, carbs, food, units) in [(8.0, 25.0, "🥣 Havregrøt", 1.0), (12.0, 20.0, "🥪 Skive", 0.8), (17.5, 22.0, "🍝 Pasta", 0.9)] {
                let meal = day.addingTimeInterval(hour * 3600)
                guard meal < now else { continue }
                events.append(KompassEvent(date: meal, kind: .carbs, carbs: carbs, food: food))
                events.append(KompassEvent(date: meal.addingTimeInterval(5 * 60), kind: .bolus, insulin: units))
                events.append(KompassEvent(date: meal.addingTimeInterval(50 * 60), kind: .bolus, insulin: 0.1, automatic: true))
            }
            day = day.addingTimeInterval(86400)
        }
        history.events = events

        history.settings.basal = [.init(start: 0, value: 0.15), .init(start: 6 * 3600, value: 0.2), .init(start: 20 * 3600, value: 0.15)]
        history.settings.carbRatio = [.init(start: 0, value: 25), .init(start: 17 * 3600, value: 22)]
        history.settings.sensitivity = [.init(start: 0, value: 15)]
        history.settings.targetLow = [.init(start: 0, value: 6)]
        history.settings.targetHigh = [.init(start: 0, value: 7)]
        history.settings.maximumBolus = 2
        history.settings.maximumBasal = 1
        history.settings.suspendThreshold = 4.2
        return history
    }

    static let now = Date()

    static func journal() -> KompassJournal {
        var memory = KompassMemory()
        memory.facts = [.init(text: "Han får bolus idet han spiser.", date: now)]
        return KompassJournal(history: history(now: now), memory: memory, previous: nil, now: now, calendar: oslo)
    }

    @Test("Kompass: the API takes the assessment and the app can read the whole answer", .timeLimit(.minutes(5)))
    func assessment() async throws {
        let journal = Self.journal()
        let reading = try #require(journal.history.readings.last)
        let document = try await KompassBrain.assess(journal: journal, reading: reading, apiKey: Self.key, by: "test")
        print("Kompass live: \(document.model), \(Int(document.seconds ?? 0)) s, \(String(format: "%.3f", document.cost ?? 0)) USD")
        #expect(!document.now.headline.isEmpty)
        #expect(!document.summary.isEmpty)
        #expect(!document.now.ahead.isEmpty)
        #expect(!document.patterns.isEmpty)
        #expect(document.settings.lanes.count == KompassBrain.laneKeys.count)
        #expect(!document.settings.verdict.isEmpty)
        // A minute and a half is what the page can wait before it feels broken.
        #expect((document.seconds ?? 0) < 150)
    }

    @Test("Kompass chat: the API takes the question and the app can read the answer", .timeLimit(.minutes(3)))
    func chat() async throws {
        let system = KompassBrain.chatSystem(journal: Self.journal().text(), document: nil)
        let answer = try await KompassBrain.chat(system: system, turns: [(role: "user", content: "Hvorfor blir han høy om kvelden?")], apiKey: Self.key)
        print("Kompass chat live: \(answer.model), \(Int(answer.seconds)) s")
        let message = try #require(InsightChat.message(fromJSON: answer.text, now: Date(), splitByDayKind: false))
        #expect(!message.text.isEmpty)
    }

    @Test("Meal estimate: the API takes the question and the app can read the estimate", .timeLimit(.minutes(3)))
    func mealEstimate() async throws {
        let estimator = MealCarbEstimator(apiKey: try #require(Self.key))
        let estimate = try await estimator.estimate(conversation: [.init(role: "user", content: "En skive grovbrød med leverpostei og et glass melk (1 dl)")])
        #expect(!estimate.items.isEmpty)
        #expect(estimate.items.reduce(0) { $0 + $1.carbsGrams } > 5)
    }
}
