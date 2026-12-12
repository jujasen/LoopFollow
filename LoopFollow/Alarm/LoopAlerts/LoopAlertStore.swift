// LoopFollow
// LoopAlertStore.swift

import Foundation
import UIKit
import UserNotifications

/// Keeps this phone subscribed to Loop's alerts, reads Loop's state document, acknowledges taps
/// and sends changed rules. The old alarms that Loop's alerts replace are turned off only while
/// both this phone's switch and Loop's own switch are on.
@MainActor
final class LoopAlertStore: ObservableObject {
    static let shared = LoopAlertStore()

    enum SubscriptionStatus: Equatable {
        case off
        case missing(String)
        case sending
        case sent(Date)
        case failed(String)
    }

    @Published private(set) var state: LoopAlertState?
    @Published private(set) var fetchedAt: Date?
    @Published private(set) var fetchError: String?
    /// Nightscout answered, and Loop has no alert document there: a Loop without alerts.
    @Published private(set) var loopDocumentMissing = false
    @Published private(set) var subscription: SubscriptionStatus = .off
    @Published private(set) var lastAck: (episode: String, at: Date, ok: Bool)?
    @Published private(set) var rulesMessage: String?
    /// Confirmations made here, by episode id, shown at once until Loop's state has them.
    @Published private(set) var localConfirmations: [String: Date] = [:]
    /// Whether iOS lets critical alerts through here (Apple's entitlement and the user's permission).
    @Published private(set) var criticalAlerts: LoopAlertCriticalStatus = .unknown

    /// Changes to Loop's own settings sent from here that its state doesn't show yet.
    @Published private(set) var remoteOverlay = LoopAlertRemoteOverlay()
    /// Why the last change to Loop's own settings didn't reach Nightscout; nil after one that did.
    @Published private(set) var remoteProblem: RemoteProblem?
    /// A change to Loop's own settings is on its way to Nightscout.
    @Published private(set) var isSendingRemote = false
    /// When this phone last asked Loop to stop the expired pod's beeping; kept (also across a
    /// relaunch) until Loop's state answers it or the pod is gone.
    @Published private(set) var podAskedAt: Date?

    struct RemoteProblem: Equatable {
        var part: LoopAlertRemotePart
        var message: String
    }

    private var remoteFollowUp: Task<Void, Never>?

    private let defaults: UserDefaults
    private var isFetching = false
    private var isSubscribing = false
    private var isFlushing = false
    private var ackQueue = LoopAlertAckQueue()

    private static let stateCacheKey = "loopAlertStateDocument"
    private static let ackQueueKey = "loopAlertPendingAcks"
    private static let localConfirmationsKey = "loopAlertLocalConfirmations"
    private static let criticalAskedKey = "loopAlertCriticalAsked"
    private static let podAskedAtKey = "loopAlertPodAskedAt"
    private static let fingerprintKey = "loopAlertSubscriptionFingerprint"
    private static let uploadedAtKey = "loopAlertSubscriptionUploadedAt"
    nonisolated private static let noDataReadingKey = "loopAlertNoDataReading"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        // The install id must be stored before the first subscription, or every launch would make
        // a new one and leave the old document behind.
        if !Storage.shared.loopAlertSettings.exists {
            var settings = Storage.shared.loopAlertSettings.value
            settings.installID = UUID().uuidString
            Storage.shared.loopAlertSettings.value = settings
        }
        if let data = defaults.data(forKey: Self.stateCacheKey),
           let raw = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        {
            state = LoopAlertState(document: raw)
            LoopTimeInRange.apply(state?.timeInRange)
        }
        if Storage.shared.loopAlertSettings.value.isOn,
           let uploaded = defaults.object(forKey: Self.uploadedAtKey) as? Date
        {
            subscription = .sent(uploaded)
        }
        if let data = defaults.data(forKey: Self.ackQueueKey), let queue = try? JSONDecoder().decode(LoopAlertAckQueue.self, from: data) {
            ackQueue = queue
        }
        if let data = defaults.data(forKey: Self.localConfirmationsKey), let stored = try? JSONDecoder().decode([String: Date].self, from: data) {
            localConfirmations = stored.filter { Date().timeIntervalSince($0.value) < 24 * 3600 }
        }
        podAskedAt = defaults.object(forKey: Self.podAskedAtKey) as? Date
        NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.didBecomeActive() }
        }
    }

    /// Back in the foreground: unsent confirmations go again, and whether critical alerts get
    /// through is checked again (the subscription's `criticalReady` follows it).
    func didBecomeActive() {
        if !ackQueue.isEmpty {
            Task { await flushAcks() }
        }
        // Opening the app shows Loop's state as it is now, also a confirmation made on another phone
        // (and, also with alerts off here, an expired pod).
        Task { await refresh(force: true) }
        Task {
            let before = criticalAlerts
            await refreshCriticalAlerts()
            if settings.usesCritical, criticalAlerts == .disabled, UIApplication.shared.applicationState == .active {
                await requestCriticalAlerts()
            }
            if criticalAlerts != before, before != .unknown {
                await ensureSubscription()
            }
        }
    }

    func refreshCriticalAlerts() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        criticalAlerts = LoopAlertCriticalStatus(settings.criticalAlertSetting)
    }

    /// Asks once for critical alerts when a kind is on Critical. iOS shows the question only with
    /// Apple's entitlement; until then it answers at once and the setting stays not supported.
    func requestCriticalAlerts() async {
        guard !defaults.bool(forKey: Self.criticalAskedKey) else { return }
        defaults.set(true, forKey: Self.criticalAskedKey)
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: NotificationAuthorization.options)
        await refreshCriticalAlerts()
        LogManager.shared.log(category: .alarm, message: "Critical alerts: \(criticalAlerts)")
    }

    var settings: LoopAlertSettings { Storage.shared.loopAlertSettings.value }

    /// The name shown to others when this phone acknowledges.
    var personName: String { settings.personName(deviceName: UIDevice.current.name) }

    /// Whether Loop's alerts have replaced the old alarms here: this phone's switch and Loop's
    /// switch both on. Nil until Loop's state is known.
    var takeoverWanted: Bool? {
        guard settings.isOn else { return false }
        if let state { return state.enabled }
        return loopDocumentMissing ? false : nil
    }

    /// This phone in Loop's list of subscribers.
    var ownSubscriber: LoopAlertState.Subscriber? {
        let id = LoopAlertNightscout.subscriptionID(installID: settings.installID)
        return state?.subscribers.first { $0.id == id }
    }

    /// For AlarmManager: no in-app alarm for what Loop now sends.
    nonisolated static func suppressesOldAlarm(_ type: AlarmType) -> Bool {
        Storage.shared.loopAlertSettings.value.alarmsReplaced && LoopAlertTakeover.replacedTypes.contains(type)
    }

    // MARK: Settings

    func update(_ change: (inout LoopAlertSettings) -> Void) {
        var settings = self.settings
        change(&settings)
        guard settings != self.settings else { return }
        let wasOn = self.settings.isOn
        let askCritical = settings.usesCritical && !self.settings.usesCritical
        Storage.shared.loopAlertSettings.value = settings
        if askCritical {
            Task {
                await refreshCriticalAlerts()
                if criticalAlerts == .disabled { await requestCriticalAlerts() }
            }
        }
        if wasOn != settings.isOn {
            LogManager.shared.log(category: .alarm, message: "Loop alerts \(settings.isOn ? "on" : "off")")
            if settings.isOn {
                // Loop's pushes and the no-data check are notifications.
                NotificationAuthorization.requestIfNeeded()
            } else {
                Self.removeNoData()
            }
        }
        applyTakeover()
        Task { await ensureSubscription() }
    }

    /// Turns the replaced old alarms off, or on again, to match `takeoverWanted`.
    func applyTakeover() {
        guard let wanted = takeoverWanted else { return }
        var settings = self.settings
        if wanted, !settings.alarmsReplaced {
            let result = LoopAlertTakeover.disable(Storage.shared.alarms.value)
            Storage.shared.alarms.value = result.alarms
            settings.replacedAlarmIDs = result.turnedOff
            settings.alarmsReplaced = true
            if let current = Observable.shared.currentAlarm.value,
               let type = result.alarms.first(where: { $0.id == current })?.type,
               LoopAlertTakeover.replacedTypes.contains(type)
            {
                AlarmManager.shared.stopAlarm()
            }
            LogManager.shared.log(category: .alarm, message: "Loop alerts replace \(result.turnedOff.count) old alarms")
        } else if !wanted, settings.alarmsReplaced {
            Storage.shared.alarms.value = LoopAlertTakeover.restore(Storage.shared.alarms.value, ids: settings.replacedAlarmIDs)
            LogManager.shared.log(category: .alarm, message: "Old alarms back on: \(settings.replacedAlarmIDs.count)")
            settings.replacedAlarmIDs = []
            settings.alarmsReplaced = false
        } else {
            return
        }
        Storage.shared.loopAlertSettings.value = settings
    }

    // MARK: Loop's state

    /// Reads Loop's state document; at most once a minute unless `force`.
    func refresh(force: Bool = false) async {
        // Also when Nightscout can't be read: what was sent from here is let go after 10 minutes.
        pruneRemoteOverlay()
        guard !isFetching else { return }
        if !force, let fetchedAt, Date().timeIntervalSince(fetchedAt) < 60 { return }
        guard let url = NightscoutUtils.constructURL(baseURL: Storage.shared.url.value, token: Storage.shared.token.value, endpoint: "/api/v1/food/", parameters: [:]),
              !Storage.shared.url.value.isEmpty
        else { return }
        isFetching = true
        defer { isFetching = false }
        if !ackQueue.isEmpty { await flushAcks() }
        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 30
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, !(200 ..< 300).contains(http.statusCode) {
                throw URLError(.badServerResponse)
            }
            let foods = (try JSONSerialization.jsonObject(with: data) as? [[String: Any]]) ?? []
            fetchedAt = Date()
            fetchError = nil
            // Loop's settings history comes in the same collection.
            LoopSettingsHistoryStore.shared.ingest(foods: foods)
            let raw = foods.first { ($0["_id"] as? String) == LoopAlertNightscout.stateID && $0["type"] as? String == LoopAlertNightscout.stateType }
                ?? foods.first { $0["type"] as? String == LoopAlertNightscout.stateType }
            if let raw, let found = LoopAlertState(document: raw) {
                if found != state { state = found }
                LoopTimeInRange.apply(found.timeInRange)
                forgetConfirmedLocally(in: found)
                pruneRemoteOverlay()
                prunePodAsk()
                loopDocumentMissing = false
                if let data = try? JSONSerialization.data(withJSONObject: raw) {
                    defaults.set(data, forKey: Self.stateCacheKey)
                }
            } else {
                state = nil
                prunePodAsk()
                loopDocumentMissing = true
                defaults.removeObject(forKey: Self.stateCacheKey)
            }
            applyTakeover()
        } catch {
            fetchError = error.localizedDescription
        }
    }

    // MARK: Subscription

    /// Sends this phone's subscription when something in it changed, or once a day; removes it
    /// when the switch is off.
    func ensureSubscription(force: Bool = false) async {
        guard !isSubscribing else { return }
        isSubscribing = true
        defer { isSubscribing = false }
        let settings = self.settings
        let id = LoopAlertNightscout.subscriptionID(installID: settings.installID)

        guard settings.isOn else {
            subscription = .off
            if defaults.string(forKey: Self.fingerprintKey) != nil {
                if (try? await send("/api/v1/food/\(id)", method: "DELETE", body: nil)) != nil {
                    defaults.removeObject(forKey: Self.fingerprintKey)
                    defaults.removeObject(forKey: Self.uploadedAtKey)
                    LogManager.shared.log(category: .alarm, message: "Loop alerts subscription removed")
                }
            }
            return
        }
        guard !Storage.shared.url.value.isEmpty else {
            subscription = .missing(LoopAlertText.missingNightscout)
            return
        }
        guard let secret = RemoteCommandInbox.secret(fromQRCodeURL: Storage.shared.loopAPNSQrCodeURL.value) else {
            subscription = .missing(LoopAlertText.missingSecret)
            return
        }
        guard let info = ReturnNotificationInfo.loopFollow() else {
            subscription = .missing(Observable.shared.loopFollowDeviceToken.value.isEmpty ? LoopAlertText.missingDeviceToken : LoopAlertText.missingAPNs)
            return
        }
        let person = personName
        await refreshCriticalAlerts()
        let criticalReady = criticalAlerts == .enabled
        let fingerprint = LoopAlertNightscout.fingerprint(settings: settings, person: person, info: info, criticalReady: criticalReady)
        let uploadedAt = defaults.object(forKey: Self.uploadedAtKey) as? Date
        if !force, fingerprint == defaults.string(forKey: Self.fingerprintKey),
           let uploadedAt, Date().timeIntervalSince(uploadedAt) < 24 * 3600
        {
            if case .sent = subscription {} else { subscription = .sent(uploadedAt) }
            return
        }

        subscription = .sending
        do {
            let push = try LoopAlertCrypto.encrypt(info, secret: secret)
            let now = Date()
            let body = try JSONSerialization.data(withJSONObject: LoopAlertNightscout.subscription(settings: settings, person: person, push: push, now: now, criticalReady: criticalReady))
            do {
                try await send("/api/v1/food/", method: "PUT", body: body)
            } catch SendError.http(let status) where status >= 500 {
                // Nightscout ≤ 15.0.6 can't replace a document stored under another created_at.
                try? await send("/api/v1/food/\(id)", method: "DELETE", body: nil)
                try await send("/api/v1/food/", method: "PUT", body: body)
            }
            defaults.set(fingerprint, forKey: Self.fingerprintKey)
            defaults.set(now, forKey: Self.uploadedAtKey)
            subscription = .sent(now)
            LogManager.shared.log(category: .alarm, message: "Loop alerts subscription sent")
        } catch SendError.http(let status) where status == 401 || status == 403 {
            subscription = .failed(LoopAlertText.tokenCannotWriteFood)
        } catch {
            subscription = .failed(error.localizedDescription)
            LogManager.shared.log(category: .alarm, message: "Loop alerts subscription failed: \(error.localizedDescription)")
        }
    }

    // MARK: Acknowledging and rules

    /// A tap on a push from Loop: tells Loop it is seen.
    func acknowledge(_ push: LoopAlertPush) {
        guard push.state == .firing else { return }
        acknowledge(alertID: push.id, kind: push.kind)
    }

    /// Confirms an episode (a tap on the push, «Bekreft» on Home): shown here at once, kept in a
    /// queue that survives a relaunch, and sent until Nightscout has taken it.
    func acknowledge(alertID: String, kind: String, now: Date = Date()) {
        if localConfirmations[alertID] == nil {
            localConfirmations[alertID] = now
            saveLocalConfirmations()
        }
        ackQueue.add(LoopAlertPendingAck(alertID: alertID, kind: kind, by: personName, at: now))
        saveAckQueue()
        Task {
            await self.flushAcks()
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            await self.refresh(force: true)
        }
    }

    /// When this phone confirmed the episode, while Loop's state doesn't show a confirmation yet.
    func localConfirmation(for episode: LoopAlertState.Episode) -> Date? {
        guard episode.ackAt == nil else { return nil }
        return localConfirmations[episode.id]
    }

    /// Unsent confirmations still waiting.
    var pendingAckCount: Int { ackQueue.items.count }

    /// Sends what is queued, oldest first; what Nightscout doesn't take stays for the next try.
    func flushAcks(now: Date = Date()) async {
        guard !isFlushing else { return }
        isFlushing = true
        defer { isFlushing = false }
        ackQueue.prune(now: now)
        for item in ackQueue.items {
            let body = LoopAlertNightscout.ack(alertID: item.alertID, kind: item.kind, by: item.by, now: item.at)
            do {
                try await post(treatment: body)
                ackQueue.remove(alertID: item.alertID)
                lastAck = (item.alertID, Date(), true)
                LogManager.shared.log(category: .alarm, message: "Loop alert \(item.alertID) acknowledged: sent")
            } catch {
                lastAck = (item.alertID, Date(), false)
                LogManager.shared.log(category: .alarm, message: "Loop alert \(item.alertID) acknowledged: not sent yet (\(error.localizedDescription))")
            }
        }
        saveAckQueue()
    }

    private func saveAckQueue() {
        if let data = try? JSONEncoder().encode(ackQueue) {
            defaults.set(data, forKey: Self.ackQueueKey)
        }
    }

    private func saveLocalConfirmations() {
        if let data = try? JSONEncoder().encode(localConfirmations) {
            defaults.set(data, forKey: Self.localConfirmationsKey)
        }
    }

    /// Loop's state shows the confirmation (or the episode is gone): the local note has done its job.
    private func forgetConfirmedLocally(in state: LoopAlertState) {
        guard !localConfirmations.isEmpty else { return }
        let kept = localConfirmations.filter { id, at in
            if let episode = state.episodes.first(where: { $0.id == id }) {
                return episode.ackAt == nil && episode.isOpen
            }
            // Not in the document yet, or dropped from it: keep for a while.
            return Date().timeIntervalSince(at) < 3600
        }
        if kept != localConfirmations {
            localConfirmations = kept
            saveLocalConfirmations()
        }
    }

    /// Sends changed shared rules to Loop, which takes them after its next run.
    func sendRules(_ rules: [LoopAlertRule]) async -> Bool {
        // A kind Loop's document doesn't have is one this Loop doesn't know; never sent to it.
        let known = state?.knownKinds ?? Set(LoopAlertKind.allCases)
        let body = LoopAlertNightscout.settingsMessage(rules: rules.filter { known.contains($0.kind) }.map { $0.clamped() }, by: personName, now: Date())
        do {
            try await post(treatment: body)
            rulesMessage = LoopAlertText.rulesSent
            return true
        } catch SendError.http(let status) where status == 401 || status == 403 {
            rulesMessage = LoopAlertText.tokenCannotWrite
        } catch {
            rulesMessage = error.localizedDescription
        }
        return false
    }

    // MARK: Loop's own settings, from here

    /// Loop's state with what was sent from here and isn't in it yet laid over it: what the
    /// settings screens show. The old alarms here still follow `state`, what Loop really does.
    var shownState: LoopAlertState? {
        state.map { remoteOverlay.applied(to: $0, person: personName, now: Date()) }
    }

    /// Something sent from here still waits for Loop's next run.
    var isWaitingForLoop: Bool { remoteOverlay.isWaiting(now: Date()) }

    /// Loop's master switch: off, no phone gets alerts from Loop.
    @discardableResult
    func setAlertsEnabledInLoop(_ isOn: Bool) async -> Bool {
        await sendRemote(.enabled) { by, now in
            LoopAlertNightscout.settingsMessage(by: by, now: now, enabled: isOn)
        } record: { overlay, now in
            overlay.enabled = LoopAlertRemoteOverlay.Sent(value: isOn, at: now)
        }
    }

    /// Mutes the Loop phone's own notifications until `until`; nil = until someone turns them on again.
    @discardableResult
    func muteLoopPhone(until: Date?) async -> Bool {
        await sendLoopPhoneMute(.on(until: until))
    }

    @discardableResult
    func unmuteLoopPhone() async -> Bool {
        await sendLoopPhoneMute(.off)
    }

    private func sendLoopPhoneMute(_ request: LoopAlertMuteRequest) async -> Bool {
        await sendRemote(.mute) { by, now in
            LoopAlertNightscout.settingsMessage(by: by, now: now, mute: request)
        } record: { overlay, now in
            overlay.mute = LoopAlertRemoteOverlay.Sent(value: request, at: now)
        }
    }

    /// The Loop phone's level for one kind, by day and by night.
    @discardableResult
    func setLoopPhoneDelivery(_ delivery: LoopAlertDelivery, for kind: LoopAlertKind) async -> Bool {
        await sendRemote(.loopPhone) { by, now in
            LoopAlertNightscout.settingsMessage(by: by, now: now, loopPhoneDelivery: [kind: delivery])
        } record: { overlay, now in
            overlay.delivery[kind] = LoopAlertRemoteOverlay.Sent(value: delivery, at: now)
        }
    }

    /// The Loop phone's night window.
    @discardableResult
    func setLoopPhoneNight(_ night: LoopAlertNight) async -> Bool {
        await sendRemote(.loopPhone) { by, now in
            LoopAlertNightscout.settingsMessage(by: by, now: now, loopPhoneNight: night)
        } record: { overlay, now in
            overlay.night = LoopAlertRemoteOverlay.Sent(value: night, at: now)
        }
    }

    // MARK: The expired pod's beeping

    /// What Home shows about an expired pod that still delivers; nil when there is none.
    /// `canWrite`: the Nightscout token can write (`nsWriteAuth`).
    func podBanner(canWrite: Bool, now: Date = Date()) -> LoopPodBanner? {
        LoopPodBanner.make(
            pod: state?.pod,
            askedAt: podAskedAt,
            updatedAt: state?.updatedAt,
            canAsk: LoopPodBanner.canAsk(state: state, canWrite: canWrite),
            now: now
        )
    }

    /// Asks Loop to confirm the pod's expiry alert, so the pod stops beeping. Loop does it after
    /// its next run and says in its state how it went. That can take a little longer than a
    /// setting (Loop has to reach the pod first), so its state is read a few more times.
    @discardableResult
    func stopPodBeeping() async -> Bool {
        await sendRemote(.pod, alsoReadAt: [420, 600, 900]) { by, now in
            LoopAlertNightscout.settingsMessage(by: by, now: now, podQuiet: true)
        } record: { _, now in
            setPodAskedAt(now)
        }
    }

    private func setPodAskedAt(_ date: Date?) {
        guard date != podAskedAt else { return }
        podAskedAt = date
        if let date {
            defaults.set(date, forKey: Self.podAskedAtKey)
        } else {
            defaults.removeObject(forKey: Self.podAskedAtKey)
        }
    }

    /// Lets go of the ask once Loop's state has answered it, or the pod it was about is gone.
    private func prunePodAsk(now: Date = Date()) {
        guard let askedAt = podAskedAt else { return }
        if let pod = state?.pod, now < pod.stopsAt,
           LoopPodBanner.pendingAsk(pod: pod, askedAt: askedAt, updatedAt: state?.updatedAt) != nil
        {
            return
        }
        setPodAskedAt(nil)
    }

    /// Posts one «Alert Settings» message for Loop's own settings. Sent, it is shown here at once
    /// (the overlay) and Loop's state is read again 20 s, 2½ and 5½ minutes later (and at
    /// `alsoReadAt`, seconds after the send).
    private func sendRemote(
        _ part: LoopAlertRemotePart,
        alsoReadAt later: [Int] = [],
        message: (_ by: String, _ now: Date) -> [String: Any],
        record: (inout LoopAlertRemoteOverlay, _ now: Date) -> Void
    ) async -> Bool {
        // A Loop that doesn't list the part would ignore it; never show it as sent.
        guard let state, state.acceptsRemote(part) else {
            remoteProblem = RemoteProblem(part: part, message: LoopAlertText.loopPhoneNeedsUpdate)
            return false
        }
        guard !isSendingRemote else { return false }
        isSendingRemote = true
        defer { isSendingRemote = false }
        let now = Date()
        do {
            try await post(treatment: message(personName, now))
            var overlay = remoteOverlay
            record(&overlay, now)
            remoteOverlay = overlay
            remoteProblem = nil
            LogManager.shared.log(category: .alarm, message: "Loop alerts: sent \(part.rawValue) to Loop")
            followUpRemote(alsoAt: later)
            return true
        } catch SendError.http(let status) where status == 401 || status == 403 {
            remoteProblem = RemoteProblem(part: part, message: LoopAlertText.tokenCannotWrite)
        } catch {
            remoteProblem = RemoteProblem(part: part, message: error.localizedDescription)
        }
        return false
    }

    /// Reads Loop's state again after it has had time to take the change, and lets go of what was
    /// sent once 10 minutes have passed.
    private func followUpRemote(alsoAt later: [Int] = []) {
        remoteFollowUp?.cancel()
        remoteFollowUp = Task { [weak self] in
            var waited = 0
            for mark in [20, 150, 330] + later {
                try? await Task.sleep(nanoseconds: UInt64(mark - waited) * 1_000_000_000)
                if Task.isCancelled { return }
                waited = mark
                await self?.refresh(force: true)
            }
            // Just past the overlay's lifetime, unless the last read already was.
            let rest = Int(LoopAlertRemoteOverlay.lifetime) + 5 - waited
            if rest > 0 {
                try? await Task.sleep(nanoseconds: UInt64(rest) * 1_000_000_000)
                if Task.isCancelled { return }
            }
            self?.pruneRemoteOverlay()
        }
    }

    private func pruneRemoteOverlay() {
        guard !remoteOverlay.isEmpty else { return }
        var overlay = remoteOverlay
        overlay.prune(confirmedBy: state, now: Date())
        if overlay != remoteOverlay { remoteOverlay = overlay }
    }

    private func post(treatment: [String: Any]) async throws {
        try await send("/api/v1/treatments", method: "POST", body: JSONSerialization.data(withJSONObject: treatment))
    }

    enum SendError: LocalizedError {
        case notConfigured
        case http(Int)

        var errorDescription: String? {
            switch self {
            case .notConfigured: return LoopAlertText.missingNightscout
            case let .http(status): return String(format: LoopAlertText.nightscoutAnswered, status)
            }
        }
    }

    private func send(_ endpoint: String, method: String, body: Data?) async throws {
        guard let url = NightscoutUtils.constructURL(baseURL: Storage.shared.url.value, token: Storage.shared.token.value, endpoint: endpoint, parameters: [:]) else {
            throw SendError.notConfigured
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = body
        }
        let (_, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200 ..< 300).contains(http.statusCode) {
            throw SendError.http(http.statusCode)
        }
    }

    // MARK: No new readings

    nonisolated static let noDataIdentifier = "loopAlert.noData"

    /// Puts LoopFollow's own notification at the latest reading + N minutes. It goes off by itself
    /// if no newer reading comes, also when LoopFollow is not running then.
    func rescheduleNoData(latestReading: Date, now: Date = Date()) {
        let settings = self.settings
        guard settings.isOn, settings.noDataIsOn else {
            Self.removeNoData()
            return
        }
        let fire = latestReading.addingTimeInterval(TimeInterval(settings.noDataMinutes * 60))
        // Already past: it was due before this fetch. Not again for the same reading.
        guard fire > now else { return }
        let key = "\(Int(latestReading.timeIntervalSince1970))-\(settings.noDataMinutes)-\(settings.noDataDelivery.day.rawValue)-\(settings.noDataDelivery.night.rawValue)-\(settings.night.start)-\(settings.night.end)"
        if defaults.string(forKey: Self.noDataReadingKey) == key { return }
        defaults.set(key, forKey: Self.noDataReadingKey)

        let content = UNMutableNotificationContent()
        content.title = String(format: LoopAlertText.noDataTitle, settings.noDataMinutes)
        content.body = String(format: LoopAlertText.noDataBody, DateFormatter.localizedString(from: latestReading, dateStyle: .none, timeStyle: .short))
        content.interruptionLevel = .timeSensitive
        let level = settings.noDataDelivery.level(night: settings.night.contains(fire))
        content.sound = level.hasSound ? .default : nil
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, fire.timeIntervalSince(now)), repeats: false)
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.noDataIdentifier])
        center.removeDeliveredNotifications(withIdentifiers: [Self.noDataIdentifier])
        center.add(UNNotificationRequest(identifier: Self.noDataIdentifier, content: content, trigger: trigger))
    }

    nonisolated static func removeNoData() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [noDataIdentifier])
        center.removeDeliveredNotifications(withIdentifiers: [noDataIdentifier])
        UserDefaults.standard.removeObject(forKey: noDataReadingKey)
    }

    // MARK: Hooks

    /// After every glucose fetch: Loop's state, the subscription and the no-data check. Loop's
    /// state is read also with «Use alerts from Loop» off here: the expired pod on Home comes
    /// from it, and is not one of Loop's alerts.
    func didFetchGlucose(latestReading: Date) {
        rescheduleNoData(latestReading: latestReading)
        let usesAlerts = settings.isOn || settings.alarmsReplaced
        Task {
            await refresh()
            if usesAlerts { await ensureSubscription() }
        }
    }

    /// A push from Loop while LoopFollow is open, or a tap on one.
    func didReceive(_ push: LoopAlertPush) {
        Task { await refresh(force: true) }
    }
}

/// What iOS says about critical alerts for LoopFollow.
enum LoopAlertCriticalStatus: Equatable {
    case unknown
    /// Apple's entitlement is there and the user allowed them: they get through silent and Focus.
    case enabled
    /// The entitlement is there, the user turned them off.
    case disabled
    /// No entitlement (yet): iOS plays a critical push as an ordinary one with sound.
    case notSupported

    init(_ setting: UNNotificationSetting) {
        switch setting {
        case .enabled: self = .enabled
        case .disabled: self = .disabled
        case .notSupported: self = .notSupported
        @unknown default: self = .unknown
        }
    }
}
