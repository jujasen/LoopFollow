// LoopFollow
// LoopAlertCard.swift

import SwiftUI

/// The open alert from Loop on Home: what it is, the glucose, and whether someone has seen it.
struct LoopAlertCard: View {
    @ObservedObject private var store = LoopAlertStore.shared
    @ObservedObject private var stored = Storage.shared.loopAlertSettings

    var body: some View {
        if stored.value.isOn, let state = store.state, state.enabled, let episode = state.openEpisode {
            LoopAlertEpisodeRow(episode: episode)
                .homeCard(padding: 10)
                .overlay(alignment: .leading) { HomeCardAccent(color: Self.color(episode.kind)) }
                .padding(.bottom, 8)
        }
    }

    static func color(_ kind: LoopAlertKind?) -> Color {
        switch kind {
        case .urgentLow, .low: return .red
        case .high: return HomePalette.warning
        default: return HomePalette.warning
        }
    }
}

struct LoopAlertEpisodeRow: View {
    let episode: LoopAlertState.Episode

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: episode.ackAt == nil ? "bell.badge.fill" : "checkmark.circle.fill")
                .foregroundColor(episode.ackAt == nil ? LoopAlertCard.color(episode.kind) : .green)
                .font(.title3)
            VStack(alignment: .leading, spacing: 2) {
                Text(Self.title(episode))
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(Self.detail(episode))
                    .font(.footnote)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }

    /// "Lavt: 3,6 mmol/L"
    static func title(_ episode: LoopAlertState.Episode) -> String {
        let name = episode.kind?.name ?? episode.kindName
        guard let glucose = episode.latestGlucose ?? episode.glucose, episode.kind?.hasThreshold == true else { return name }
        return "\(name): \(LoopAlertFormat.glucose(glucose))"
    }

    /// "Julia har sett det 14:02 · Stille til 14:32", or "Ikke bekreftet ennå".
    static func detail(_ episode: LoopAlertState.Episode, now: Date = Date()) -> String {
        guard let ackAt = episode.ackAt else { return LoopAlertText.notConfirmed }
        var parts = [String(format: LoopAlertText.seenBy, episode.ackBy ?? "", LoopAlertFormat.time(ackAt))]
        if let quiet = episode.quietUntil, quiet > now {
            parts.append(String(format: LoopAlertText.quietUntil, LoopAlertFormat.time(quiet)))
        }
        return parts.joined(separator: " · ")
    }
}
