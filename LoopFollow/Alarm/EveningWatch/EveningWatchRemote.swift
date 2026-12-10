// LoopFollow
// EveningWatchRemote.swift

import Combine
import Foundation

/// Changing Loop's high watch settings from LoopFollow. Loop says it takes them with `remote: 2`
/// in `loopSettings.eveningWatch`. A change goes as an «Insight Feedback» treatment with action
/// `watch` and a text of comma-separated `key:value` pairs, only the keys that changed. Loop
/// clamps every value to its own ranges (`EveningWatchSettings.clamped` in Loop), saves and
/// uploads its profile again, which is where LoopFollow reads the result. Change both apps together.
extension EveningWatch {
    /// The `remote` a Loop must upload for LoopFollow to offer the editor.
    static let remoteSettingsVersion = 2

    /// The action of the «Insight Feedback» treatment.
    static let remoteAction = "watch"

    /// The settings as the editor holds them. Glucose in mmol/L, insulin in units, times in
    /// minutes after local midnight. What Loop's profile lacks takes Loop's own default.
    struct RemoteDraft: Equatable {
        var mode: LoopSettings.Mode = .off
        var followsAI = true
        var allDay = false
        var start = 19 * 60
        var end = 60
        var lateFrom = 23 * 60
        var risingFrom = 9.0
        var highFrom = 11.0
        var startUnits = 0.5
        var maximumIOB = 1.6
        var maximumPerEvening = 1.5
        var dosesPerEvening = 4
        var minutesBetween = 45

        // The same ranges and steps as Loop's own screen (`EveningWatchSettings` in Loop).
        static let risingRange = 8.0 ... 13.0
        static let highRange = 9.0 ... 16.0
        static let glucoseStep = 0.5
        static let startUnitsRange = 0.1 ... 0.8
        static let startUnitsStep = 0.05
        static let maximumIOBRange = 0.3 ... 2.0
        static let maximumIOBStep = 0.1
        static let maximumPerEveningRange = 0.1 ... 2.0
        static let maximumPerEveningStep = 0.05
        static let dosesPerEveningRange = 1 ... 4
        static let minutesBetweenRange = 45 ... 180
        static let minutesBetweenStep = 15

        init() {}

        init(_ settings: LoopSettings) {
            let standard = RemoteDraft()
            mode = settings.mode ?? standard.mode
            followsAI = settings.followsAI ?? standard.followsAI
            allDay = settings.allDay ?? standard.allDay
            start = settings.start ?? standard.start
            end = settings.end ?? standard.end
            lateFrom = settings.lateFrom ?? standard.lateFrom
            risingFrom = settings.risingFromMmol ?? standard.risingFrom
            highFrom = settings.highFromMmol ?? standard.highFrom
            startUnits = settings.startUnits ?? standard.startUnits
            maximumIOB = settings.maximumIOB ?? standard.maximumIOB
            maximumPerEvening = settings.maximumPerEvening ?? standard.maximumPerEvening
            dosesPerEvening = settings.dosesPerEvening ?? standard.dosesPerEvening
            minutesBetween = settings.minutesBetween ?? standard.minutesBetween
        }

        /// A decimal for the message: a "." whatever the phone's language, at most two decimals
        /// ("9.5", "0.35", "1.0"), never a "," or ":".
        static func number(_ value: Double) -> String {
            var text = String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), value)
            if text.hasSuffix("0") { text.removeLast() }
            return text
        }

        private static func flag(_ isOn: Bool) -> String { isOn ? "on" : "off" }

        /// Every setting as the message writes it, in the contract's order.
        var pairs: [(key: String, value: String)] {
            [
                ("mode", mode.rawValue),
                ("followsAI", Self.flag(followsAI)),
                ("allDay", Self.flag(allDay)),
                ("start", String(start)),
                ("end", String(end)),
                ("lateFrom", String(lateFrom)),
                ("risingFrom", Self.number(risingFrom)),
                ("highFrom", Self.number(highFrom)),
                ("startUnits", Self.number(startUnits)),
                ("maximumIOB", Self.number(maximumIOB)),
                ("maximumPerEvening", Self.number(maximumPerEvening)),
                ("dosesPerEvening", String(dosesPerEvening)),
                ("minutesBetween", String(minutesBetween)),
            ]
        }

        /// The settings that differ from `base`, as they would be sent. Decimals are compared as
        /// written, so a stepper's rounding noise is not a change.
        func changes(from base: RemoteDraft) -> [(key: String, value: String)] {
            zip(pairs, base.pairs).compactMap { mine, theirs in mine.value == theirs.value ? nil : mine }
        }

        func hasChanges(from base: RemoteDraft) -> Bool { !changes(from: base).isEmpty }

        /// The message text with only what differs from `base`: "mode:suggest,risingFrom:9.5".
        /// Nil when nothing differs.
        func text(changedFrom base: RemoteDraft) -> String? {
            let changed = changes(from: base)
            return changed.isEmpty ? nil : EveningWatch.remoteText(changed)
        }

        /// The draft when Loop's settings changed under it: what the user hasn't touched follows
        /// Loop, what they have changed stays.
        func rebased(from old: RemoteDraft, to new: RemoteDraft) -> RemoteDraft {
            var result = new
            func keep<Value: Equatable>(_ keyPath: WritableKeyPath<RemoteDraft, Value>) {
                if self[keyPath: keyPath] != old[keyPath: keyPath] { result[keyPath: keyPath] = self[keyPath: keyPath] }
            }
            keep(\.mode)
            keep(\.followsAI)
            keep(\.allDay)
            keep(\.start)
            keep(\.end)
            keep(\.lateFrom)
            keep(\.risingFrom)
            keep(\.highFrom)
            keep(\.startUnits)
            keep(\.maximumIOB)
            keep(\.maximumPerEvening)
            keep(\.dosesPerEvening)
            keep(\.minutesBetween)
            return result
        }

        /// Loop's settings with this draft's values in them, to show while Loop hasn't answered.
        func applied(to settings: LoopSettings) -> LoopSettings {
            var shown = settings
            shown.mode = mode
            shown.followsAI = followsAI
            shown.allDay = allDay
            shown.start = start
            shown.end = end
            shown.lateFrom = lateFrom
            shown.risingFromMmol = risingFrom
            shown.highFromMmol = highFrom
            shown.startUnits = startUnits
            shown.maximumIOB = maximumIOB
            shown.maximumPerEvening = maximumPerEvening
            shown.dosesPerEvening = dosesPerEvening
            shown.minutesBetween = minutesBetween
            return shown
        }
    }

    /// «Forget the learned dose», alone in its message.
    static let remoteResetLearnedText = remoteText([("resetLearned", "on")])

    /// "key:value,key:value". A value never has a "," or ":" in it; one that did would be dropped
    /// with its key, so it can't be read as another setting.
    static func remoteText(_ pairs: [(key: String, value: String)]) -> String {
        pairs
            .filter { !$0.value.contains(",") && !$0.value.contains(":") && !$0.value.isEmpty }
            .map { "\($0.key):\($0.value)" }
            .joined(separator: ",")
    }

    /// What was sent to Loop and hasn't come back in its profile yet. Shown instead of the
    /// profile's values for up to 10 minutes, so the screen doesn't snap back to the old ones.
    struct RemotePending: Equatable {
        static let lifetime: TimeInterval = 10 * 60

        /// Everything as it stood when it was sent (the whole draft, so two sends in a row add
        /// up); nil when only the learned dose was reset.
        var draft: RemoteDraft?
        var resetLearned = false
        var sentAt: Date

        func holds(now: Date) -> Bool {
            now.timeIntervalSince(sentAt) < Self.lifetime
        }

        /// Whether Loop's profile now has what was sent.
        func isConfirmed(by settings: LoopSettings?) -> Bool {
            guard let settings else { return false }
            if let draft, RemoteDraft(settings).hasChanges(from: draft) { return false }
            if resetLearned, settings.learnedUnits != nil { return false }
            return true
        }

        /// Loop's settings with what was sent laid over them, while it holds.
        func shown(over settings: LoopSettings?, now: Date) -> LoopSettings? {
            guard var shown = settings, holds(now: now) else { return settings }
            if let draft { shown = draft.applied(to: shown) }
            if resetLearned { shown.learnedUnits = nil }
            return shown
        }
    }
}

/// Sends changes to Loop's high watch and keeps what was sent until Loop's profile has it.
@MainActor
final class EveningWatchRemoteStore: ObservableObject {
    static let shared = EveningWatchRemoteStore()

    /// Sent and not in Loop's profile yet.
    @Published private(set) var pending: EveningWatch.RemotePending?
    @Published private(set) var isSending = false
    /// Why the last send failed; nil after one that went through.
    @Published private(set) var problem: String?

    private var followUp: Task<Void, Never>?
    private var profileObserver: AnyCancellable?

    init() {
        // The profile came back: what it now has is no longer waiting.
        profileObserver = Storage.shared.eveningWatchLoopSettings.$value.sink { [weak self] settings in
            Task { @MainActor [weak self] in self?.letGo(confirmedBy: settings) }
        }
    }

    /// Something sent from here still waits for Loop.
    var isWaitingForLoop: Bool { pending?.holds(now: Date()) ?? false }

    /// Loop's settings as the screens show them: the profile's, with what was sent from here and
    /// hasn't come back yet laid over them.
    func shown(_ settings: EveningWatch.LoopSettings?, now: Date = Date()) -> EveningWatch.LoopSettings? {
        pending.map { $0.shown(over: settings, now: now) } ?? settings
    }

    /// Sends what differs between `draft` and `base` in one message. True when it was sent, or
    /// when there was nothing to send.
    @discardableResult
    func send(_ draft: EveningWatch.RemoteDraft, base: EveningWatch.RemoteDraft) async -> Bool {
        guard let text = draft.text(changedFrom: base) else { return true }
        return await post(text) { $0.draft = draft }
    }

    /// Asks Loop to forget the dose the high watch has learned.
    @discardableResult
    func resetLearnedDose() async -> Bool {
        await post(EveningWatch.remoteResetLearnedText) { $0.resetLearned = true }
    }

    private func post(_ text: String, record: (inout EveningWatch.RemotePending) -> Void) async -> Bool {
        guard !isSending else { return false }
        isSending = true
        defer { isSending = false }
        guard await LoopInsightFeedbackSender.send(action: EveningWatch.remoteAction, helpful: nil, comment: nil, target: nil, text: text) else {
            problem = Storage.shared.nsWriteAuth.value ? EveningWatchText.sendFailed : EveningWatchText.cannotWrite
            LogManager.shared.log(category: .alarm, message: "High watch change not sent (\(text))")
            return false
        }
        let now = Date()
        var next = pending.flatMap { $0.holds(now: now) ? $0 : nil } ?? EveningWatch.RemotePending(sentAt: now)
        record(&next)
        next.sentAt = now
        pending = next
        problem = nil
        LogManager.shared.log(category: .alarm, message: "High watch change sent to Loop: \(text)")
        followUpProfile()
        return true
    }

    /// Loop uploads its profile once it has taken the change (after its next run): read it 20 s,
    /// 2½ and 5½ minutes on, and let go of what was sent when 10 minutes have passed.
    private func followUpProfile() {
        followUp?.cancel()
        followUp = Task { [weak self] in
            var waited = 0
            for mark in [20, 150, 330] {
                try? await Task.sleep(nanoseconds: UInt64(mark - waited) * 1_000_000_000)
                if Task.isCancelled { return }
                waited = mark
                TaskScheduler.shared.rescheduleTask(id: .profile, to: Date())
            }
            try? await Task.sleep(nanoseconds: UInt64(Int(EveningWatch.RemotePending.lifetime) + 5 - waited) * 1_000_000_000)
            if Task.isCancelled { return }
            self?.letGo(confirmedBy: Storage.shared.eveningWatchLoopSettings.value)
        }
    }

    private func letGo(confirmedBy settings: EveningWatch.LoopSettings?) {
        guard let pending else { return }
        if !pending.holds(now: Date()) || pending.isConfirmed(by: settings) {
            self.pending = nil
        }
    }
}
