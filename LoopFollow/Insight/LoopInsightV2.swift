// LoopFollow
// LoopInsightV2.swift

// The insight as Loop has made it since 28 November 2026: the patterns worked out in Loop (kindergarten
// and home days, each meal followed to the next), the assessment of now against the times most like
// it, how the assessments have gone, the AI's few points, and what the family has told it. LoopFollow
// shows it and sends the family's word back to Loop as «Insight Feedback» treatments.

import Foundation

struct LoopInsightSlot: Codable, Equatable, Identifiable {
    var id: String { dayKind + "-" + slotID }
    var dayKind: String
    var slotID: String
    var slotName: String
    var timeLabel: String
    var days: Int
    var endHighDays: Int
    var lowDays: Int
    var medianStartMmol: Double?
    var medianPeakMmol: Double?
    var medianEndMmol: Double?
    var medianCarbsGrams: Double?
    var medianGramsPerUnit: Double?
    var settingGramsPerUnit: Double?
    var endsAtNextMeal: Bool
    var recentEnds: [Double?]
    var firstHour: Int
    var lastHour: Int

    var isKindergarten: Bool { dayKind == "kindergarten" }
}

struct LoopInsightEpisode: Codable, Equatable {
    var date: Date
    var dayKind: String
    var slotID: String
    var slotName: String
    var carbsGrams: Double
    var foods: [String]
    var bolusUnits: Double
    var startMmol: Double?
    var peakMmol: Double?
    var endMmol: Double?
    var lowestMmol: Double?
    var end: Date
    var endIsNextMeal: Bool

    var wentLow: Bool { (lowestMmol ?? 99) < 3.9 }
}

struct LoopInsightBolusTiming: Codable, Equatable {
    var entries: Int
    var withBolusAtEntry: Int
    var lateMeals: [Date]
}

struct LoopInsightNights: Codable, Equatable {
    var nights: Int
    var rising: Int
    var falling: Int
    var lowNights: Int
    var medianChangeMmol: Double?
}

struct LoopInsightAnalysis: Codable, Equatable {
    var computedAt: Date
    var days: Int
    var kindergartenDays: Int
    var homeDays: Int
    var todayKind: String
    var slots: [LoopInsightSlot]
    var bolusTiming: LoopInsightBolusTiming
    var nights: LoopInsightNights?
    var recommendations: [LoopInsightSuggestion]
    var todayMeals: [LoopInsightEpisode]

    /// A suggestion or meal this app can't read is left out rather than losing the rest.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        computedAt = try container.decode(Date.self, forKey: .computedAt)
        days = try container.decodeIfPresent(Int.self, forKey: .days) ?? 21
        kindergartenDays = try container.decodeIfPresent(Int.self, forKey: .kindergartenDays) ?? 0
        homeDays = try container.decodeIfPresent(Int.self, forKey: .homeDays) ?? 0
        todayKind = try container.decodeIfPresent(String.self, forKey: .todayKind) ?? "home"
        slots = (try container.decodeIfPresent([LoopInsightLossy<LoopInsightSlot>].self, forKey: .slots) ?? []).compactMap(\.value)
        bolusTiming = (try? container.decodeIfPresent(LoopInsightBolusTiming.self, forKey: .bolusTiming)) ?? LoopInsightBolusTiming(entries: 0, withBolusAtEntry: 0, lateMeals: [])
        nights = try? container.decodeIfPresent(LoopInsightNights.self, forKey: .nights)
        recommendations = (try container.decodeIfPresent([LoopInsightLossy<LoopInsightSuggestion>].self, forKey: .recommendations) ?? []).compactMap(\.value)
        todayMeals = (try container.decodeIfPresent([LoopInsightLossy<LoopInsightEpisode>].self, forKey: .todayMeals) ?? []).compactMap(\.value)
    }
}

struct LoopInsightFeedback: Codable, Equatable {
    var helpful: Bool
    var comment: String?
    var date: Date
}

struct LoopInsightAI: Codable, Equatable {
    struct Highlight: Codable, Equatable, Hashable {
        var title: String
        var detail: String
        /// "good", "watch" or "problem".
        var tone: String
    }

    var headline: String
    var highlights: [Highlight]
    var createdAt: Date
    var feedback: LoopInsightFeedback?
}

struct LoopInsightOutcomeGroup: Codable, Equatable {
    var count: Int
    var median2h: Double
    var over10: Int
    var under4: Int
    var lowestMedian: Double
    var medianUnits: Double?
}

struct LoopInsightAssessment: Codable, Equatable, Identifiable {
    struct Situation: Codable, Equatable {
        var mmol: Double
        var change15: Double
        var insulinOnBoard: Double
        var carbsOnBoard: Double
    }

    struct Outcome: Codable, Equatable {
        var after2h: Double?
        var lowest3h: Double?
        var correctionUnits: Double
        var carbsGrams: Double
        /// "right", "wrong" or "unclear".
        var verdict: String
    }

    var id: String
    var date: Date
    var situation: Situation
    /// "low", "inRange", "correctionHelps", "comesDown", "mixed" or "tooFew".
    var kind: String
    var without: LoopInsightOutcomeGroup?
    var with: LoopInsightOutcomeGroup?
    var loopRecommendedUnits: Double?
    var outcome: Outcome?
    var feedback: LoopInsightFeedback?
}

struct LoopInsightAccuracy: Codable, Equatable {
    struct Line: Codable, Equatable {
        var kind: String
        var count: Int
        var right: Int
        var wrong: Int
    }

    var lines: [Line]
    var helpful: Int
    var notHelpful: Int
}

struct LoopInsightProfile: Codable, Equatable {
    struct MealSlot: Codable, Equatable, Hashable {
        var id: String
        var name: String
        var minuteOfDay: Int
    }

    struct Note: Codable, Equatable, Hashable, Identifiable {
        var id: String
        var text: String
        /// "family" or "learned".
        var source: String
    }

    var kindergartenWeekdays: [Int]
    var kindergartenMeals: [MealSlot]
    var notes: [Note]
    var proposed: [Note]
}

/// Loop's two sets of settings, one for kindergarten days and one for home days. Only 06–17
/// can differ; Loop changes to the set for the coming day at 17:00.
struct LoopInsightDayProfiles: Codable, Equatable {
    struct Item: Codable, Equatable {
        /// Seconds from midnight.
        var start: Double
        var value: Double
    }

    struct Set: Codable, Equatable {
        var carbRatio: [Item]
        var insulinSensitivityMmol: [Item]
        var basalRate: [Item]
    }

    var enabled: Bool
    /// "kindergarten" or "home".
    var active: String?
    var wanted: String
    var planned: String
    var chosen: String?
    var forTomorrow: Bool
    var lastSwitch: Date?
    var lastError: String?
    var kindergarten: Set?
    var home: Set?
    var dayStartHour: Int?
    var dayEndHour: Int?
    /// From a Loop of 1 December 2026 or later: Loop takes a therapy-settings command for one set
    /// (`day-set`). An older Loop doesn't know the key and would change the set in use, so a set
    /// is only edited from here when this is true.
    var remoteEdit: Bool?

    var canEditSets: Bool { enabled && remoteEdit == true }

    func set(_ kind: String) -> Set? {
        kind == "kindergarten" ? kindergarten : kind == "home" ? home : nil
    }

    static func name(_ kind: String?) -> String {
        switch kind {
        case "kindergarten": return "🏫 " + String(localized: "Kindergarten", table: "LoopInsight", comment: "Insight profile: header of kindergarten days and meals")
        case "home": return "🏠 " + String(localized: "Home", table: "LoopInsight", comment: "Day sets: the set for home days")
        default: return "–"
        }
    }

    static func value(at time: Double, in items: [Item]) -> Double? {
        let sorted = items.sorted { $0.start < $1.start }
        return (sorted.last { $0.start <= time } ?? sorted.first)?.value
    }

    struct Row: Equatable {
        var start: Double
        var end: Double
        var kindergarten: Double
        var home: Double
    }

    /// The daytime of both sets, in stretches where neither changes.
    static func rows(_ kindergarten: [Item], _ home: [Item], from start: Double = 6 * 3600, to end: Double = 17 * 3600) -> [Row] {
        let starts = Swift.Set([start] + (kindergarten + home).map(\.start).filter { $0 >= start && $0 < end }).sorted()
        var rows: [Row] = []
        for (index, time) in starts.enumerated() {
            let stop = index + 1 < starts.count ? starts[index + 1] : end
            guard let a = value(at: time, in: kindergarten), let b = value(at: time, in: home) else { continue }
            if let last = rows.last, abs(last.kindergarten - a) < 1e-9, abs(last.home - b) < 1e-9 {
                rows[rows.count - 1].end = stop
            } else {
                rows.append(Row(start: time, end: stop, kindergarten: a, home: b))
            }
        }
        return rows
    }
}

/// How the last «Activate» or «Undo» sent from LoopFollow went, as Loop shares it.
struct LoopInsightRemoteActivation: Codable, Equatable {
    /// The suggestion's id.
    var target: String
    /// "activate" or "undo".
    var action: String
    var ok: Bool
    var message: String?
    var date: Date
}

// MARK: - Words, as Loop shows them

enum LoopInsightNowText {
    static func mmol(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(1)))
    }

    static func units(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0 ... 2)))
    }

    static func title(_ kind: String) -> String {
        switch kind {
        case "low": return String(localized: "No insulin now", table: "LoopInsight", comment: "Insight now: glucose is low or heading low")
        case "inRange": return String(localized: "In range, nothing to do", table: "LoopInsight", comment: "Insight now: glucose is in range")
        case "correctionHelps": return String(localized: "A correction has helped before", table: "LoopInsight", comment: "Insight now: like this before, glucose mostly stayed high without more insulin")
        case "comesDown": return String(localized: "Usually comes down by itself", table: "LoopInsight", comment: "Insight now: like this before, glucose mostly came down without more insulin")
        case "mixed": return String(localized: "Has gone both ways before", table: "LoopInsight", comment: "Insight now: like this before, glucose sometimes stayed high and sometimes came down")
        default: return String(localized: "Few times like this before", table: "LoopInsight", comment: "Insight now: too few similar moments to go by")
        }
    }

    static func kindName(_ kind: String) -> String {
        switch kind {
        case "low": return String(localized: "No insulin (low)", table: "LoopInsight", comment: "Insight accuracy: kind of assessment")
        case "correctionHelps": return String(localized: "Correction helps", table: "LoopInsight", comment: "Insight accuracy: kind of assessment")
        case "comesDown": return String(localized: "Comes down by itself", table: "LoopInsight", comment: "Insight accuracy: kind of assessment")
        case "mixed": return String(localized: "Both ways", table: "LoopInsight", comment: "Insight accuracy: kind of assessment")
        default: return kind
        }
    }

    static func situation(_ assessment: LoopInsightAssessment) -> String {
        let change = assessment.situation.change15
        let trend = change >= 0.3 ? "↑" : change <= -0.3 ? "↓" : "→"
        return String(format: String(localized: "%1$@ %2$@ · %3$@ U on board · %4$@ g carbs on board", table: "LoopInsight", comment: "Insight now: the situation (1: glucose)(2: arrow)(3: insulin on board)(4: carbs on board)"),
                      mmol(assessment.situation.mmol), trend, units(assessment.situation.insulinOnBoard), assessment.situation.carbsOnBoard.formatted(.number.precision(.fractionLength(0))))
    }

    static func detail(_ assessment: LoopInsightAssessment) -> String? {
        switch assessment.kind {
        case "low":
            return String(localized: "Glucose is under 5, falling, or Loop forecasts under 4. The low watch follows it.", table: "LoopInsight", comment: "Insight now: why no insulin")
        case "tooFew":
            return String(format: String(localized: "Only %d times like this in the last four weeks. Go by Loop's recommendation and the high watch.", table: "LoopInsight", comment: "Insight now: too few similar moments (1: count)"), assessment.without?.count ?? 0)
        default:
            return nil
        }
    }

    static func loop(_ assessment: LoopInsightAssessment) -> String? {
        guard assessment.kind != "low", assessment.kind != "inRange" else { return nil }
        if let units = assessment.loopRecommendedUnits, units >= 0.05 {
            return String(format: String(localized: "Loop recommends %@ U now.", table: "LoopInsight", comment: "Insight now: Loop's recommended bolus (1: units)"), Self.units(units))
        }
        return String(localized: "Loop recommends no bolus now.", table: "LoopInsight", comment: "Insight now: Loop recommends nothing")
    }
}

// MARK: - The family's word, to Loop

enum LoopInsightFeedbackSender {
    static let eventType = "Insight Feedback"

    /// Puts the message in Nightscout for Loop, which reads it after its next loop.
    static func send(action: String, helpful: Bool? = nil, comment: String? = nil, target: String? = nil, text: String? = nil, until: Date? = nil) async -> Bool {
        guard Storage.shared.nsWriteAuth.value,
              let url = NightscoutUtils.constructURL(baseURL: Storage.shared.url.value, token: Storage.shared.token.value, endpoint: "/api/v1/treatments", parameters: [:])
        else { return false }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var body: [String: Any] = [
            "eventType": eventType,
            "created_at": formatter.string(from: Date()),
            "enteredBy": "LoopFollow",
            "action": action,
        ]
        if let helpful { body["helpful"] = helpful }
        if let comment, !comment.isEmpty { body["comment"] = comment }
        if let target { body["target"] = target }
        if let text, !text.isEmpty { body["text"] = text }
        if let until { body["until"] = formatter.string(from: until) }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        guard let (_, response) = try? await URLSession.shared.data(for: request) else { return false }
        return (response as? HTTPURLResponse).map { (200 ..< 300).contains($0.statusCode) } ?? false
    }
}

/// The AI chat in the insight, straight to Claude with the key built into LoopFollow (the same one
/// the meal estimate uses). The answer is held to `InsightChat.schema`.
enum LoopInsightChatClient {
    static var isAvailable: Bool { MealCarbEstimator.builtInKey(Bundle.main.infoDictionary) != nil }

    static func ask(system: String, turns: [(role: String, content: String)]) async throws -> String {
        guard let key = MealCarbEstimator.builtInKey(Bundle.main.infoDictionary) else {
            throw MealCarbEstimator.EstimateError.server("No AI key in this build")
        }
        var lastError: Error = MealCarbEstimator.EstimateError.server("No AI model available")
        for model in MealCarbEstimator.models {
            var request = URLRequest(url: MealCarbEstimator.endpoint)
            request.httpMethod = "POST"
            request.timeoutInterval = 150
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue(key, forHTTPHeaderField: "x-api-key")
            request.setValue(MealCarbEstimator.anthropicVersion, forHTTPHeaderField: "anthropic-version")
            let body: [String: Any] = [
                "model": model,
                "max_tokens": 16000,
                "system": [["type": "text", "text": system, "cache_control": ["type": "ephemeral"]]],
                "messages": turns.map { ["role": $0.role == "assistant" ? "assistant" : "user", "content": $0.content] },
                "output_config": [
                    "effort": "medium",
                    "format": ["type": "json_schema", "schema": InsightChat.schema] as [String: Any],
                ] as [String: Any],
            ]
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            let (data, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, !(200 ..< 300).contains(http.statusCode) {
                let message = MealCarbEstimator.serverMessage(from: data) ?? HTTPURLResponse.localizedString(forStatusCode: http.statusCode)
                if MealCarbEstimator.isUnknownModel(message, statusCode: http.statusCode) {
                    lastError = MealCarbEstimator.EstimateError.server(message)
                    continue
                }
                throw MealCarbEstimator.EstimateError.server(message)
            }
            struct Response: Decodable {
                struct Block: Decodable {
                    var type: String
                    var text: String?
                }

                var content: [Block]
            }
            guard let answer = try? JSONDecoder().decode(Response.self, from: data) else {
                throw MealCarbEstimator.EstimateError.unreadableResponse
            }
            return answer.content.filter { $0.type == "text" }.compactMap(\.text).joined()
        }
        throw lastError
    }
}
