// LoopFollow
// LoopPodBanner.swift

import SwiftUI

/// The banner on Home while the pod is expired and still delivers insulin (72 to 80 hours). In
/// those hours the pod itself beeps until someone confirms its alert. Loop does that; LoopFollow
/// only asks Loop through Nightscout (`podQuiet` in «Alert Settings») and shows what Loop's state
/// document says about it (contract: pod quiet v1).
struct LoopPodBanner: Equatable {
    enum Phase: Equatable {
        /// The pod beeps, and nothing asked from here waits for Loop.
        case beeping
        /// Asked from here; Loop takes it after its next run.
        case asked
        /// Asked from here more than 15 minutes ago, and Loop's state still doesn't answer.
        case noAnswer
        /// Loop tried and didn't reach the pod.
        case failed(at: Date)
        /// Nobody has to do anything: the pod's alert is confirmed.
        case quiet(at: Date?, by: String?)
    }

    /// How long an ask waits for Loop before the banner says Loop hasn't answered.
    static let answerTimeout: TimeInterval = 15 * 60

    var phase: Phase
    /// 80 hours: the pod stops delivering insulin.
    var stopsAt: Date
    /// The last hour before that: the pod has started a new alert.
    var isLastHour: Bool
    /// Whether this phone can ask Loop: Loop takes it, and LoopFollow may write to Nightscout.
    var canAsk: Bool

    /// When the pod starts beeping again after having been stopped.
    var lastHourStartsAt: Date { stopsAt.addingTimeInterval(-3600) }

    /// The pod's alert is confirmed: it doesn't beep now.
    var isQuiet: Bool {
        if case .quiet = phase { return true }
        return false
    }

    /// «Stopp pipingen» is there while the pod beeps and this phone can ask.
    var showsButton: Bool { canAsk && !isQuiet }

    /// Sent and waiting: the button stays, disabled, and says «Sendt».
    var isWaiting: Bool { phase == .asked }

    /// Whether this phone can ask Loop to stop the beeping: Loop lists `pod` in `remote`, and the
    /// Nightscout token can write.
    static func canAsk(state: LoopAlertState?, canWrite: Bool) -> Bool {
        canWrite && state?.acceptsRemote(.pod) == true
    }

    /// The ask that Loop's state hasn't answered yet; nil when nothing was asked or the answer is
    /// there. Only a document written after the send can answer: it then shows the beeping
    /// stopped, a failed try after the ask, or a stop after the ask (and a new alert since).
    static func pendingAsk(pod: LoopAlertState.Pod, askedAt: Date?, updatedAt: Date?) -> Date? {
        guard let askedAt else { return nil }
        // Asked before this pod expired: that was about an earlier pod.
        if let expiredAt = pod.expiredAt, askedAt < expiredAt { return nil }
        guard let updatedAt, updatedAt > askedAt else { return askedAt }
        if !pod.beeping { return nil }
        if let failedAt = pod.failedAt, failedAt > askedAt { return nil }
        if let quietAt = pod.quietAt, quietAt > askedAt { return nil }
        return askedAt
    }

    /// What Home shows. `askedAt`: when this phone last asked; `updatedAt`: when Loop wrote the
    /// state document `pod` comes from. Nil: no banner (no expired pod, or it has stopped, which
    /// the pod tile says).
    static func make(pod: LoopAlertState.Pod?, askedAt: Date?, updatedAt: Date?, canAsk: Bool, now: Date) -> LoopPodBanner? {
        guard let pod, now < pod.stopsAt else { return nil }
        func banner(_ phase: Phase) -> LoopPodBanner {
            LoopPodBanner(phase: phase, stopsAt: pod.stopsAt, isLastHour: now >= pod.lastHourStartsAt, canAsk: canAsk)
        }
        if let waiting = pendingAsk(pod: pod, askedAt: askedAt, updatedAt: updatedAt) {
            if now.timeIntervalSince(waiting) < answerTimeout { return banner(.asked) }
            // Given up on. If the document says the pod is quiet anyway, that is what is shown.
            if pod.beeping { return banner(.noAnswer) }
        }
        if !pod.beeping { return banner(.quiet(at: pod.quietAt, by: pod.quietBy)) }
        // A stop after the failed try has settled it, also if Loop left `failedAt` behind.
        if let failedAt = pod.failedAt, pod.quietAt.map({ failedAt > $0 }) ?? true {
            return banner(.failed(at: failedAt))
        }
        return banner(.beeping)
    }

    // MARK: In words

    /// «Poden er utgått og piper», «Poden er utgått», and in the last hour «Poden stopper kl. 16:00».
    var title: String {
        if isLastHour { return String(format: LoopAlertText.podStopsAtTitle, LoopAlertFormat.time(stopsAt)) }
        return isQuiet ? LoopAlertText.podExpiredTitle : LoopAlertText.podExpiredBeepingTitle
    }

    /// How long the pod still delivers, and that it must be changed.
    var deadline: String {
        isLastHour ? LoopAlertText.podNoInsulinAfter : String(format: LoopAlertText.podDeliversUntil, LoopAlertFormat.time(stopsAt))
    }

    /// Where the beeping stands; nil while it beeps and the button says the rest.
    var status: String? {
        switch phase {
        case .beeping:
            return canAsk ? nil : LoopAlertText.podStopInLoop
        case .asked:
            return LoopAlertText.podAsked
        case .noAnswer:
            return canAsk ? LoopAlertText.podNoAnswer : LoopAlertText.podStopInLoop
        case let .failed(at):
            let failed = String(format: LoopAlertText.podFailed, LoopAlertFormat.time(at))
            return canAsk ? failed : failed + " " + LoopAlertText.podStopInLoop
        case let .quiet(at, by):
            let next = isLastHour
                ? String(format: LoopAlertText.podBeepsWhenStopped, LoopAlertFormat.time(stopsAt))
                : String(format: LoopAlertText.podBeepsAgainAt, LoopAlertFormat.time(lastHourStartsAt))
            // Loop has not said the beeping was stopped (the pod may not have begun yet): nothing
            // is claimed about it, only what comes.
            guard at != nil else { return isLastHour ? next : nil }
            return Self.stopped(at: at, by: by) + " " + next
        }
    }

    /// «Pipingen er stoppet av Julia kl. 14:02.», «… i Loop kl. 14:02.», or just that it is stopped.
    static func stopped(at: Date?, by: String?) -> String {
        guard let at else { return LoopAlertText.podQuiet }
        let time = LoopAlertFormat.time(at)
        guard let by = by?.trimmingCharacters(in: .whitespacesAndNewlines), !by.isEmpty else {
            return String(format: LoopAlertText.podQuietAt, time)
        }
        if by == LoopAlertState.Pod.stoppedInLoop { return String(format: LoopAlertText.podQuietInLoop, time) }
        return String(format: LoopAlertText.podQuietBy, by, time)
    }
}

/// The card on Home: the expired pod, how long it still delivers, and «Stopp pipingen».
struct LoopPodBannerCard: View {
    @ObservedObject private var store = LoopAlertStore.shared
    @ObservedObject private var writeAuth = Storage.shared.nsWriteAuth

    var body: some View {
        // Redrawn every 30 seconds, so «sent» turns into «no answer», the last hour begins and the
        // card leaves when the pod stops, all on time.
        TimelineView(.periodic(from: .now, by: 30)) { context in
            if let banner = store.podBanner(canWrite: writeAuth.value, now: max(context.date, Date())) {
                LoopPodBannerRow(
                    banner: banner,
                    // Only while there is something to try again.
                    problem: banner.showsButton ? store.remoteProblem.flatMap { $0.part == .pod ? $0.message : nil } : nil,
                    isSending: store.isSendingRemote,
                    onStop: { Task { await store.stopPodBeeping() } }
                )
                .homeCard(padding: 10)
                .overlay(alignment: .leading) { HomeCardAccent(color: banner.isLastHour ? .red : HomePalette.warning) }
                .padding(.bottom, 8)
            }
        }
    }
}

struct LoopPodBannerRow: View {
    let banner: LoopPodBanner
    /// Why the last ask didn't reach Nightscout.
    var problem: String? = nil
    var isSending = false
    var onStop: (() -> Void)? = nil

    private var tint: Color { banner.isLastHour ? .red : HomePalette.warning }

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: banner.isQuiet ? "speaker.slash.fill" : "speaker.wave.2.fill")
                .foregroundColor(banner.isQuiet ? .secondary : tint)
                .font(.title3)
                .frame(width: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                // Every text keeps its full height: Home squeezes its cards before it scrolls.
                Text(banner.title)
                    .font(.subheadline.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                Text(banner.deadline)
                    .font(.footnote)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let status = banner.status {
                    Text(status)
                        .font(.footnote)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let problem {
                    Text(problem)
                        .font(.footnote)
                        .foregroundColor(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if banner.showsButton, let onStop {
                    Button(banner.isWaiting ? LoopAlertText.podAskSent : LoopAlertText.podStopBeeping, action: onStop)
                        .buttonStyle(.borderedProminent)
                        .tint(tint)
                        .controlSize(.small)
                        .disabled(banner.isWaiting || isSending)
                        .padding(.top, 4)
                }
            }
            Spacer(minLength: 0)
        }
    }
}
