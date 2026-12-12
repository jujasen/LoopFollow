// LoopFollow
// LoopTimeInRangeTests.swift

import Foundation
@testable import LoopFollow
import Testing

/// The time-in-range range set in Loop, read from Loop's state document (`timeInRange`, mg/dL).
struct LoopTimeInRangeTests {
    @Test func readsTheRangeFromLoopsDocument() {
        let state = LoopAlertState(document: ["type": LoopAlertNightscout.stateType, "timeInRange": ["low": 70, "high": 140.5]])
        #expect(state?.timeInRange == LoopTimeInRange(low: 70, high: 140.5))
    }

    @Test func anOlderLoopOrABrokenRangeIsNone() {
        #expect(LoopAlertState(document: ["type": LoopAlertNightscout.stateType])?.timeInRange == nil)
        #expect(LoopTimeInRange(json: NSNull()) == nil)
        #expect(LoopTimeInRange(json: ["low": 70]) == nil)
        #expect(LoopTimeInRange(json: ["low": 3.9, "high": 10]) == nil, "mmol/L is not what Loop sends")
        #expect(LoopTimeInRange(json: ["low": 120, "high": 130]) == nil, "too narrow")
    }

    @Test func aRangeWithAFixedModeTakesThatMode() {
        let standard = LoopTimeInRange(low: GlucoseThresholds.tirLow, high: GlucoseThresholds.tirHigh)
        #expect(standard.mode == .tir)
        let tight = LoopTimeInRange(low: GlucoseThresholds.titrLow, high: GlucoseThresholds.titrHigh)
        #expect(tight.mode == .titr)
        #expect(LoopTimeInRange(low: 72, high: 162).mode == .custom)
    }

    @Test func knowsWhenThePhoneAlreadyHasLoopsRange() {
        let standard = LoopTimeInRange(low: GlucoseThresholds.tirLow, high: GlucoseThresholds.tirHigh)
        #expect(standard.isApplied(mode: .tir, low: 55, high: 250), "a fixed mode ignores the phone's own lines")
        #expect(!standard.isApplied(mode: .custom, low: 70, high: 180))
        let own = LoopTimeInRange(low: 72, high: 162)
        #expect(own.isApplied(mode: .custom, low: 72.2, high: 161.9))
        #expect(!own.isApplied(mode: .custom, low: 70, high: 180))
        #expect(!own.isApplied(mode: .tir, low: 72, high: 162))
    }
}
