// LoopFollow
// LoopTimeInRange.swift

import Foundation

/// The range time in range is counted in, set in Loop and shared in Loop's state document
/// (`timeInRange`, mg/dL), so every LoopFollow counts the same (Julia, 12 December 2026: "man skal
/// kunne sette time in range i loop også skal det gjelder for alle i loop follow også").
///
/// While "Follow Loop" is on (the default), Loop's range becomes this phone's range: the matching
/// fixed mode when there is one, otherwise a custom range with Loop's low and high.
struct LoopTimeInRange: Equatable {
    var low: Double
    var high: Double

    /// Loop's `timeInRange`: null, missing, not an object, or a range that makes no sense is none.
    init?(json raw: Any?) {
        guard let raw = raw as? [String: Any] else { return nil }
        func number(_ value: Any?) -> Double? {
            if let n = value as? NSNumber { return n.doubleValue }
            if let s = value as? String { return Double(s) }
            return nil
        }
        guard let low = number(raw["low"]), let high = number(raw["high"]),
              (40 ... 120).contains(low), (100 ... 300).contains(high), high - low >= 20
        else { return nil }
        self.init(low: low, high: high)
    }

    init(low: Double, high: Double) {
        self.low = low
        self.high = high
    }

    /// The fixed mode with this range, or custom.
    var mode: TimeInRangeDisplayMode {
        TimeInRangeDisplayMode.allCases.first { mode in
            guard let fixed = mode.fixedThresholds else { return false }
            return abs(fixed.low - low) < 1 && abs(fixed.high - high) < 1
        } ?? .custom
    }

    /// Whether this phone's range is Loop's already.
    func isApplied(mode current: TimeInRangeDisplayMode, low currentLow: Double, high currentHigh: Double) -> Bool {
        let wanted = mode
        guard current == wanted else { return false }
        guard wanted == .custom else { return true }
        return abs(currentLow - low) < 0.5 && abs(currentHigh - high) < 0.5
    }

    /// Takes Loop's range on this phone, when following Loop. Writes only a real change, as each
    /// write redraws the statistics and the chart.
    static func apply(_ range: LoopTimeInRange?, storage: Storage = .shared) {
        guard let range, storage.timeInRangeFollowsLoop.value else { return }
        let current = TimeInRangeDisplayMode(rawValue: storage.timeInRangeModeRaw.value) ?? .tir
        guard !range.isApplied(mode: current, low: storage.lowLine.value, high: storage.highLine.value) else { return }
        let mode = range.mode
        if mode == .custom {
            if abs(storage.lowLine.value - range.low) >= 0.5 { storage.lowLine.value = range.low }
            if abs(storage.highLine.value - range.high) >= 0.5 { storage.highLine.value = range.high }
        }
        if current != mode { storage.timeInRangeModeRaw.value = mode.rawValue }
        Observable.shared.chartSettingsChanged.value = true
    }
}
