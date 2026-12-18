// LoopFollow
// KompassFollow.swift

import Foundation
import SwiftUI

/// Kompass in LoopFollow: where it finds Nightscout and the AI key, and how a proposal is turned
/// on (sent to Loop on his phone, which makes the change and answers).
///
/// The page itself, the journal and the AI are the same files as in Loop. Whichever phone opens
/// the page makes the assessment; it is stored in Nightscout, so the other phone shows the same.
@MainActor
enum KompassFollow {
    enum Failure: LocalizedError {
        case cannotWrite
        case notSent
        case noAnswer
        case loop(String)

        var errorDescription: String? {
            switch self {
            case .cannotWrite: return "LoopFollow kan bare lese Nightscout, så den kan ikke sende dette til Loop. Gi LoopFollow en token med careportal-rollen (Innstillinger → Nightscout)."
            case .notSent: return "Fikk ikke sendt til Loop: Nightscout tok ikke imot. Prøv igjen."
            case .noAnswer: return "Loop har ikke svart ennå. Sjekk i Loop om endringen er gjort før du prøver igjen."
            case let .loop(message): return message
            }
        }
    }

    static let nightscout = KompassNightscout(request: request)

    static let store = KompassStore(host: KompassHost(
        app: "LoopFollow",
        apiKey: { MealCarbEstimator.builtInKey(Bundle.main.infoDictionary) },
        nightscout: nightscout,
        range: {
            guard let range = LoopAlertStore.shared.state?.timeInRange else { return 3.9 ... 10 }
            let low = (range.low / Kompass.mgdlPerMmol * 10).rounded() / 10
            let high = (range.high / Kompass.mgdlPerMmol * 10).rounded() / 10
            return low ... max(high, low + 1)
        },
        activate: { try await activate($0) },
        activateNote: "Sendes til Loop på Walters telefon, som gjør endringen ved neste runde. Det kan ta noen minutter."
    ))

    // MARK: The settings sets

    /// The two sets of settings (kindergarten and home) were edited on the old insight page.
    /// They are still edited from here: Loop tells in its own document what each set holds.
    struct More: View {
        @ObservedObject private var insight = LoopInsightStore.shared
        @State private var editing: DaySetTarget?

        private var sets: LoopInsightDayProfiles? {
            guard let sets = insight.document?.insight.dayProfiles, sets.canEditSets else { return nil }
            return sets
        }

        var body: some View {
            VStack(alignment: .leading, spacing: 10) {
                if let sets {
                    Text("Innstillingssett").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                    ForEach(["kindergarten", "home"], id: \.self) { kind in
                        if let set = sets.set(kind) {
                            Button {
                                editing = DaySetTarget(kind: kind, isActive: sets.active == kind, set: set, dayStartHour: sets.dayStartHour ?? 6, dayEndHour: sets.dayEndHour ?? 17)
                            } label: {
                                HStack {
                                    Text(verbatim: LoopInsightDayProfiles.name(kind)).font(.subheadline)
                                    if sets.active == kind {
                                        Text("i bruk").font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(sets == nil ? 0 : 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground).opacity(sets == nil ? 0 : 1), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .sheet(item: $editing) { target in
                TherapySettingsView(daySet: target)
            }
            .task { await insight.refresh() }
        }
    }

    private nonisolated static func request(_ path: String, _ query: [URLQueryItem]) -> URLRequest? {
        var parameters: [String: String] = [:]
        for item in query {
            parameters[item.name] = item.value ?? ""
        }
        guard let url = NightscoutUtils.constructURL(baseURL: Storage.shared.url.value, token: Storage.shared.token.value, endpoint: path, parameters: parameters) else { return nil }
        return URLRequest(url: url)
    }

    /// Sends the change to Loop the way the old insight chat did (an «Insight Feedback» treatment
    /// with action `proposal`), and waits for Loop's answer in its insight document.
    private static func activate(_ proposal: InsightChatProposal) async throws {
        guard Storage.shared.nsWriteAuth.value else { throw Failure.cannotWrite }
        guard let data = try? JSONEncoder().encode(proposal), let json = String(data: data, encoding: .utf8) else { throw Failure.notSent }
        let sent = Date()
        guard await LoopInsightFeedbackSender.send(action: "proposal", target: proposal.id, text: json) else { throw Failure.notSent }
        // Loop reads it after its next loop, at most every two minutes, and shares the result.
        for _ in 0 ..< 48 {
            try await Task.sleep(nanoseconds: 10 * 1_000_000_000)
            guard let document = try? await nightscout.document(type: "loopInsight"),
                  let result = (document["insight"] as? [String: Any])?["remoteActivation"] as? [String: Any],
                  result["target"] as? String == proposal.id,
                  let date = (result["date"] as? String).flatMap(Kompass.date), date > sent.addingTimeInterval(-60)
            else { continue }
            if result["ok"] as? Bool == true { return }
            throw Failure.loop(result["message"] as? String ?? "Loop gjorde ikke endringen.")
        }
        throw Failure.noAnswer
    }
}
