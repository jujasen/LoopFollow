// LoopFollow
// InsightBoardTests.swift

import Foundation
@testable import LoopFollow
import SwiftUI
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

    @Test("a review asked for here says it was sent, then what Loop says, never a wait without an end")
    func reviewAskedForFromHere() {
        var board = Self.board()
        let asked = Date(timeIntervalSince1970: 1_796_290_000)
        func status(after seconds: TimeInterval) -> InsightBoard.ReviewStatus? {
            LoopInsightView.reviewStatus(board, askedAt: asked, now: asked.addingTimeInterval(seconds))
        }
        // Not asked: whatever Loop says.
        #expect(LoopInsightView.reviewStatus(board, askedAt: nil) == nil)
        // Sent, and Loop has not run yet.
        #expect(status(after: 60)?.state == InsightBoard.ReviewStatus.asked)
        // A quarter of an hour without a word from Loop.
        #expect(status(after: 16 * 60)?.state == InsightBoard.ReviewStatus.noAnswer)
        #expect(status(after: 16 * 60)?.date == asked)

        // Loop is at it, also when it started on its own before being asked.
        board.reviewingSince = asked.addingTimeInterval(-120)
        board.reviewStatus = .init(state: InsightBoard.ReviewStatus.working, date: asked.addingTimeInterval(-120), detail: nil)
        #expect(status(after: 16 * 60)?.state == InsightBoard.ReviewStatus.working)

        // It failed, and says why.
        board.reviewingSince = nil
        board.reviewStatus = .init(state: InsightBoard.ReviewStatus.failed, date: asked.addingTimeInterval(200), detail: "Nettverket ble borte")
        #expect(status(after: 300)?.detail == "Nettverket ble borte")
        #expect(InsightBoardSections<EmptyView, EmptyView>.reviewProblem(board.reviewStatus!, review: nil)?.contains("Nettverket ble borte.") == true)

        // A failure from before it was asked is not the answer to it.
        board.reviewStatus = .init(state: InsightBoard.ReviewStatus.failed, date: asked.addingTimeInterval(-3600), detail: "Gammel feil")
        #expect(status(after: 60)?.state == InsightBoard.ReviewStatus.asked)

        // The new review is there: nothing more to say.
        board.reviewStatus = nil
        board.review = InsightBoard.Review(id: "r", createdAt: asked.addingTimeInterval(600), model: "claude-opus-5-5", summary: "Rolig", findings: [], rejected: [])
        #expect(status(after: 16 * 60) == nil)
    }

    @Test("a fact written here shows until Loop's own list has it")
    func factsOnTheirWayToLoop() throws {
        let now = Date(timeIntervalSince1970: 1_796_290_000)
        let notes = [
            LoopInsightView.PendingNote(text: "Han sover middag 12–14", date: now.addingTimeInterval(-60)),
            LoopInsightView.PendingNote(text: "Tåler lite insulin om natten", date: now.addingTimeInterval(-120)),
            LoopInsightView.PendingNote(text: "Gammelt", date: now.addingTimeInterval(-25 * 3600)),
        ]
        let json = String(decoding: try JSONEncoder().encode(notes), as: UTF8.self)
        #expect(LoopInsightView.pendingNotes(json, known: [], now: now).map(\.text) == ["Han sover middag 12–14", "Tåler lite insulin om natten"])
        #expect(LoopInsightView.pendingNotes(json, known: ["Tåler lite insulin om natten"], now: now).map(\.text) == ["Han sover middag 12–14"])
        #expect(LoopInsightView.pendingNotes("ikke json", known: [], now: now).isEmpty)
    }
}
