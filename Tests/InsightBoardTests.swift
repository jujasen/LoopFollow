// LoopFollow
// InsightBoardTests.swift

import Foundation
@testable import LoopFollow
import Testing

/// The board Loop shares from 3 December 2026 (InsightBoard.swift, the same file in both apps).
struct InsightBoardTests {
    private static func board() -> InsightBoard {
        let now = Date(timeIntervalSince1970: 1_796_287_560)
        return InsightBoard(
            computedAt: now,
            now: InsightBoard.Now(
                date: now, mmol: 9.8, change15: 0.7, headline: "Stiger, men på vei ned", tone: .good,
                past: [.init(minutes: -60, mmol: 8.2), .init(minutes: 0, mmol: 9.8)],
                forecast: [.init(minutes: 0, mmol: 9.8), .init(minutes: 120, mmol: 7.6)],
                similar: .init(minutes: 120, low: 7, high: 10, median: 8.5, count: 9),
                markers: [.init(kind: .carbs, minutes: -58, label: "🥪 16 g")],
                expectation: "9,8 → Loop venter 7,6 om 2 t",
                drivers: [.init(symbol: "🥪", symbolIsSystem: false, text: "16 g kl. 08:48 · 0,8 E", tone: .neutral)],
                balance: .init(insulinUnits: 0.65, carbsNeedUnits: 0.5, text: "0,15 E mer enn maten trenger", tone: .good),
                action: "Ingenting å gjøre.", actionTone: .neutral
            ),
            settings: [
                InsightBoard.Check(
                    id: "isf-75600-all", title: "ISF 21–00", value: "14", set: nil, status: .tooWeak, statusText: "For svak",
                    detail: "Virker som ~11, Loop regner med 14 · 11 av 13 dager", evidence: [0.5, nil, 0.6],
                    change: .init(id: "insulin_sensitivity|both|21-24|14.000>11.000", label: "14 → 11", reason: "Her virker insulinet som ISF ~11, ikke 14.", state: .open, activatedAt: nil, canUndo: false)
                ),
            ],
            days: InsightBoard.Days(dates: [now], rows: [.init(id: "evening", title: "Kveld", cells: [.init(miss: 2.4, percent: nil, tone: .bad)])], markers: [.init(day: 0, symbol: "⚙", text: "ISF")], headline: "Kveld i går: Loop bommet med +3,7."),
            meals: [.init(title: "I dag", meals: [.init(date: now, name: "🥪 Skive ×3", amounts: "16 g · 0,8 E", course: "8,2 → 9,8", outcome: .ongoing, outcomeText: "Pågår", why: nil, curve: [8.2, 9.8])], folded: false)],
            splitByDayKind: false
        )
    }

    private static func document(board: Any) throws -> [String: Any] {
        [
            "_id": LoopInsightDocument.id,
            "type": LoopInsightDocument.documentType,
            "version": 1,
            "uploadedAt": "2026-12-03T08:52:05Z",
            "aiEnabled": false,
            "aiUsageToday": ["calls": 0, "dollars": 0],
            "insight": ["board": board],
        ]
    }

    @Test("the board Loop shares is read as Loop wrote it")
    func readsTheBoard() throws {
        let board = Self.board()
        let encoded = try JSONSerialization.jsonObject(with: InsightBoard.encoder().encode(board))
        let found = try #require(LoopInsightDocument.find(in: [try Self.document(board: encoded)]))
        #expect(found.insight.board == board)
        #expect(found.insight.board?.changes.first?.id == "insulin_sensitivity|both|21-24|14.000>11.000")
    }

    @Test("a board this app can't read is left out, not the insight")
    func aBrokenBoardIsLeftOut() throws {
        var encoded = try #require(JSONSerialization.jsonObject(with: InsightBoard.encoder().encode(Self.board())) as? [String: Any])
        encoded["settings"] = "unreadable"
        let found = try #require(LoopInsightDocument.find(in: [try Self.document(board: encoded)]))
        #expect(found.insight.board == nil)
    }
}
