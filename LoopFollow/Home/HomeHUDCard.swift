// LoopFollow
// HomeHUDCard.swift

import SwiftUI

/// The top of Home, one card like the top of Loop's status screen: the glucose
/// with trend and delta in large type, a small loop ring with its age and the
/// glucose age at the trailing edge, and under a line the four numbers (active
/// insulin, active carbs, basal and the forecast). The sensor and pod have
/// their own tiles under it. Pull down on it to refresh, as before.
/// While the chart is being scrubbed it shows the scrubbed time instead.
struct HomeHUDCard: View {
    @ObservedObject var infoManager: InfoManager
    /// Nightscout is set up, so there is a loop to show.
    var showsLoop: Bool
    /// The four numbers under the glucose, or nil without Nightscout.
    var numbers: HomeNumbersRow?
    var onRefresh: (() -> Void)?

    @ObservedObject private var bgText = Observable.shared.bgText
    @ObservedObject private var bgTextColor = Observable.shared.bgTextColor
    @ObservedObject private var bgStale = Observable.shared.bgStale
    @ObservedObject private var directionText = Observable.shared.directionText
    @ObservedObject private var deltaText = Observable.shared.deltaText
    @ObservedObject private var minAgoText = Observable.shared.minAgoText
    @ObservedObject private var loopStatusText = Observable.shared.loopStatusText
    @ObservedObject private var isNotLooping = Observable.shared.isNotLooping
    @ObservedObject private var cgmSensorState = Observable.shared.cgmSensorState
    @ObservedObject private var lastLoopTime = Observable.shared.alertLastLoopTime
    @ObservedObject private var retro = RetroSelection.shared

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                HStack(alignment: .center, spacing: 10) {
                    glucoseColumn
                    Spacer(minLength: 4)
                    VStack(alignment: .trailing, spacing: 4) {
                        if showsLoop {
                            loopColumn
                        }
                        glucoseDetail
                    }
                }
                statusLines
                if let numbers {
                    Divider()
                    numbers
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
        }
        .scrollIndicators(.hidden)
        .refreshable { onRefresh?() }
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
        .overlay {
            if retro.snapshot != nil {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(RetroSnapshot.accent.opacity(0.18))
                    .allowsHitTesting(false)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    // MARK: Loop ring

    private var loopColumn: some View {
        TimelineView(.periodic(from: .now, by: 15)) { context in
            let lastLoop = (lastLoopTime.value ?? 0) > 0 ? Date(timeIntervalSince1970: lastLoopTime.value ?? 0) : nil
            let freshness = ringFreshness(lastLoop: lastLoop, now: context.date)
            HStack(spacing: 5) {
                LoopRingView(freshness: freshness, isOpenLoop: loopStatusText.value == "⏀", lineWidth: 3)
                    .frame(width: 16, height: 16)
                Text(LoopFreshness.ageText(lastLoop: lastLoop, now: context.date))
                    .font(.subheadline.weight(.medium).monospacedDigit())
                    .foregroundStyle(freshness == .stale ? Color.red : .secondary)
                    .lineLimit(1)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(loopAccessibilityLabel(lastLoop: lastLoop, now: context.date))
        }
    }

    /// A failed last run never reads as fresh, the way Loop's ring only counts completed runs.
    private func ringFreshness(lastLoop: Date?, now: Date) -> LoopFreshness {
        let freshness = LoopFreshness(lastLoop: lastLoop, now: now)
        if loopStatusText.value == "X", freshness == .fresh {
            return .aging
        }
        return freshness
    }

    private func loopAccessibilityLabel(lastLoop: Date?, now: Date) -> String {
        guard lastLoop != nil else {
            return String(localized: "Loop: no runs seen yet", table: "Home")
        }
        return String(format: String(localized: "Loop ran %@ ago", table: "Home", comment: "1: e.g. 2 min"), LoopFreshness.ageText(lastLoop: lastLoop, now: now))
    }

    // MARK: Glucose

    private var glucoseColumn: some View {
        let snapshot = retro.snapshot
        let isStale = snapshot == nil && bgStale.value
        let delta = snapshot?.deltaText ?? deltaText.value

        return HStack(alignment: .center, spacing: 10) {
            Text(snapshot?.bgText ?? bgText.value)
                .font(.system(size: 72, weight: .black))
                .monospacedDigit()
                .foregroundStyle(Self.readable(snapshot?.bgColor ?? bgTextColor.value))
                .strikethrough(isStale, pattern: .solid, color: .red)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .layoutPriority(1)
            VStack(alignment: .leading, spacing: -4) {
                Text(snapshot?.directionText ?? directionText.value)
                    .font(.system(size: 40, weight: .black))
                if !delta.isEmpty {
                    Text(delta)
                        .font(.system(size: 24, weight: .bold))
                        .monospacedDigit()
                }
            }
            .lineLimit(1)
            // Always at full size: with four characters (12,3) the column was squeezed until
            // the arrow was cut away. The value shrinks instead.
            .fixedSize()
            .layoutPriority(2)
        }
        .accessibilityElement(children: .combine)
    }

    /// "mmol/L · 3 min", under the loop ring.
    private var glucoseDetail: some View {
        let unit = UnitSettingsStore.shared.glucoseUnit.rawValue
        let detail = retro.snapshot == nil
            ? [unit, minAgoText.value].filter { !$0.isEmpty }.joined(separator: " · ")
            : unit
        return Text(detail)
            .font(.footnote.weight(.medium).monospacedDigit())
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }

    /// The scrubbed time, or what is wrong with the sensor or the loop, across the card.
    @ViewBuilder
    private var statusLines: some View {
        if let snapshot = retro.snapshot {
            Label(snapshot.timeText, systemImage: "clock.arrow.circlepath")
                .font(.footnote.weight(.semibold))
                .padding(.horizontal, 8)
                .padding(.vertical, 2)
                .background(Capsule().fill(RetroSnapshot.accent.opacity(0.3)))
        } else {
            if let state = cgmSensorState.value {
                Text("CGM: \(state.summary)")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(HomePalette.warning)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if showsLoop, isNotLooping.value {
                Text(loopStatusText.value)
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
    }

    /// The BG colours from «Color BG Text», with yellow darkened so it can be read on white.
    private static func readable(_ color: Color) -> Color {
        color == .yellow ? HomePalette.highGlucose : color
    }
}

extension HomePalette {
    static let highGlucose = Color(UIColor {
        $0.userInterfaceStyle == .dark ? .systemYellow : UIColor(red: 0.72, green: 0.53, blue: 0.00, alpha: 1)
    })
}
