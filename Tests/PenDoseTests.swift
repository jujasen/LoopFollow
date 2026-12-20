// LoopFollow
// PenDoseTests.swift

@testable import LoopFollow
import XCTest

/// Insulin given by pen: the command Loop reads, and how the dose shows up in Loop's log.
final class PenDoseTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_797_768_000)

    func testPayloadHasTheKeysLoopReads() {
        let givenAt = now.addingTimeInterval(-20 * 60)
        let payload = PenDose.payload(units: 1.5, givenAt: givenAt, otp: "123456", now: now, format: RemoteCommandInbox.format)
        XCTAssertEqual(payload["pen-dose"] as? Double, 1.5)
        XCTAssertEqual(payload["pen-dose-time"] as? String, RemoteCommandInbox.format(givenAt))
        XCTAssertEqual(payload["otp"] as? String, "123456")
        // Never read as insulin to give.
        XCTAssertNil(payload["bolus-entry"])
        XCTAssertNil(payload["meal-bolus"])
    }

    func testAFutureTimeIsSentAsNow() {
        let payload = PenDose.payload(units: 1, givenAt: now.addingTimeInterval(120), otp: "1", now: now, format: RemoteCommandInbox.format)
        XCTAssertEqual(payload["pen-dose-time"] as? String, RemoteCommandInbox.format(now))
    }

    func testTheStatusCardDoesNotCountItAsABolus() {
        let payload = PenDose.payload(units: 2, givenAt: now, otp: "1", now: now, format: RemoteCommandInbox.format)
        let summary = LoopAPNSService.summary(of: payload)
        XCTAssertNil(summary.units)
    }

    func testPenDoseInLoopsLogShowsWhenItWasGiven() throws {
        let loggedAt = now
        let givenAt = now.addingTimeInterval(-30 * 60)
        let dose = try XCTUnwrap(LoggedDose(document: [
            "date": RemoteCommandInbox.format(loggedAt),
            "units": 1.5,
            "source": "pen",
            "givenAt": RemoteCommandInbox.format(givenAt),
            "delivered": true,
        ]))
        XCTAssertEqual(dose.source, .pen)
        XCTAssertEqual(dose.date.timeIntervalSince1970, loggedAt.timeIntervalSince1970, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(dose.givenAt).timeIntervalSince1970, givenAt.timeIntervalSince1970, accuracy: 0.01)
        XCTAssertEqual(dose.shownDate.timeIntervalSince1970, givenAt.timeIntervalSince1970, accuracy: 0.01)
    }

    /// A pen dose someone else logged warns on the bolus screen, like any dose from elsewhere.
    func testAPenDoseCountsAsFromElsewhere() {
        let dose = LoggedDose(date: now.addingTimeInterval(-5 * 60), units: 1, source: .pen)
        XCTAssertEqual(DoseGuard.fromElsewhere(logged: [dose], commands: [], now: now), [dose])
    }
}
