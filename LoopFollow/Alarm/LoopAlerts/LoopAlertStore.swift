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
    @Published private(set) var alarmAuthorization: LoopAlertAlarmAuthorization = .unsupported

    private let defaults: UserDefaults
    private var isFetching = false
    private var isSubscribing = false
    private var isFlushing = false
    private var ackQueue = LoopAlertAckQueue()

    private static let stateCacheKey = "loopAlertStateDocument"
    private static let ackQueueKey = "loopAlertPendingAcks"
    private static let localConfirmationsKey = "loopAlertLocalConfirmations"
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
        alarmAuthorization = LoopAlertAlarms.authorization
        NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.didBecomeActive() }
        }
    }

    /// Back in the foreground: unsent confirmations go again, and AlarmKit is asked for when a kind
    /// is on Alarm and it hasn't been asked yet.
    func didBecomeActive() {
        let authorization = LoopAlertAlarms.authorization
        if authorization != alarmAuthorization {
            // `alarmReady` in the subscription follows it.
            alarmAuthorization = authorization
            Task { await ensureSubscription() }
        }
        if !ackQueue.isEmpty {
            Task { await flushAcks() }
        }
        if settings.usesAlarm, alarmAuthorization == .notDetermined, UIApplication.shared.applicationState == .active {
            Task { await requestAlarmAuthorization() }
        }
    }

    func requestAlarmAuthorization() async {
        alarmAuthorization = await LoopAlertAlarms.requestAuthorization()
        await ensureSubscription()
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
        let askAlarm = settings.usesAlarm && !self.settings.usesAlarm
        Storage.shared.loopAlertSettings.value = settings
        if askAlarm, LoopAlertAlarms.authorization == .notDetermined {
            Task { await requestAlarmAuthorization() }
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
                forgetConfirmedLocally(in: found)
                loopDocumentMissing = false
                if let data = try? JSONSerialization.data(withJSONObject: raw) {
                    defaults.set(data, forKey: Self.stateCacheKey)
                }
            } else {
                state = nil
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
        let alarmReady = LoopAlertAlarms.authorization == .authorized
        alarmAuthorization = LoopAlertAlarms.authorization
        let fingerprint = LoopAlertNightscout.fingerprint(settings: settings, person: person, info: info, alarmReady: alarmReady)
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
            let body = try JSONSerialization.data(withJSONObject: LoopAlertNightscout.subscription(settings: settings, person: person, push: push, now: now, alarmReady: alarmReady))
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

    /// Confirms an episode (a tap, «Bekreft» on Home, «Åpne» on the alarm): shown here at once,
    /// kept in a queue that survives a relaunch, and sent until Nightscout has taken it.
    func acknowledge(alertID: String, kind: String, now: Date = Date()) {
        LoopAlertAlarms.silence(kind: kind)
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

    /// After every glucose fetch: Loop's state, the subscription and the no-data check.
    func didFetchGlucose(latestReading: Date) {
        rescheduleNoData(latestReading: latestReading)
        guard settings.isOn || settings.alarmsReplaced else { return }
        Task {
            await refresh()
            await ensureSubscription()
        }
    }

    /// A push from Loop while LoopFollow is open, or a tap on one.
    func didReceive(_ push: LoopAlertPush) {
        Task { await refresh(force: true) }
    }

    /// A push from Loop as it arrives (woken in the background, or shown in the foreground):
    /// firing on Alarm rings the alarm; someone saw it, or it is over, takes the alarm away.
    /// Returns whether an alarm rings for it.
    @discardableResult
    func handleIncoming(_ push: LoopAlertPush) async -> Bool {
        switch push.state {
        case .firing:
            guard settings.isOn else { return false }
            return await LoopAlertAlarms.ring(push)
        case .acknowledged, .ended:
            LoopAlertAlarms.silence(kind: push.kind)
            return false
        }
    }
}
