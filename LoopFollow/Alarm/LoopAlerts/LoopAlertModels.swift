// LoopFollow
// LoopAlertModels.swift

import CryptoKit
import Foundation

/// Alerts from Loop («Varsler fra Loop»). Loop on Walter's phone evaluates every alert after each
/// loop and each CGM reading, keeps the episodes and sends a push to every LoopFollow that has
/// subscribed. LoopFollow does not evaluate these alerts itself; it subscribes, acknowledges,
/// shows the open episode and can change the shared rules. Everything goes through Nightscout:
/// documents in the food collection, messages as treatments (contract: Loop's alerts v1).
///
/// All glucose values in the documents are mg/dL, all durations whole minutes.
enum LoopAlertKind: String, Codable, CaseIterable, Identifiable {
    case urgentLow
    case low
    case high
    case notLooping
    case pumpFailure

    var id: String { rawValue }

    /// Whether the rule has a glucose threshold.
    var hasThreshold: Bool {
        switch self {
        case .urgentLow, .low, .high: return true
        case .notLooping, .pumpFailure: return false
        }
    }
}

enum LoopAlertSound: String, Codable, CaseIterable, Identifiable {
    /// Sound day and night.
    case always
    /// Sound outside the night window, silent inside it.
    case day
    /// Always silent.
    case never

    var id: String { rawValue }
}

/// The rule for one kind, the same for everyone. Loop clamps what it is sent.
struct LoopAlertRule: Codable, Equatable, Identifiable {
    var kind: LoopAlertKind
    var isOn: Bool
    /// mg/dL; ignored for notLooping and pumpFailure.
    var threshold: Double
    /// Minutes the condition has to last.
    var delay: Int
    /// Minutes between pushes while nobody has acknowledged; 0 = never repeat.
    var `repeat`: Int
    /// Minutes of silence after someone acknowledged.
    var quiet: Int

    var id: String { kind.rawValue }

    static func `default`(_ kind: LoopAlertKind) -> LoopAlertRule {
        switch kind {
        case .urgentLow: return LoopAlertRule(kind: kind, isOn: true, threshold: 54, delay: 0, repeat: 5, quiet: 15)
        case .low: return LoopAlertRule(kind: kind, isOn: true, threshold: 70, delay: 0, repeat: 15, quiet: 30)
        case .high: return LoopAlertRule(kind: kind, isOn: true, threshold: 252, delay: 30, repeat: 30, quiet: 120)
        case .notLooping: return LoopAlertRule(kind: kind, isOn: true, threshold: 0, delay: 20, repeat: 30, quiet: 60)
        case .pumpFailure: return LoopAlertRule(kind: kind, isOn: true, threshold: 0, delay: 0, repeat: 30, quiet: 60)
        }
    }

    static var defaults: [LoopAlertRule] { LoopAlertKind.allCases.map(LoopAlertRule.default) }

    /// The same limits Loop applies, so what is shown here is what Loop will use.
    func clamped() -> LoopAlertRule {
        var rule = self
        func clamp<T: Comparable>(_ value: T, _ low: T, _ high: T) -> T { min(max(value, low), high) }
        rule.delay = clamp(rule.delay, 0, 120)
        switch kind {
        case .urgentLow:
            rule.isOn = true
            rule.threshold = clamp(rule.threshold, 40, 70)
            rule.repeat = clamp(rule.repeat, 5, 15)
            rule.quiet = clamp(rule.quiet, 5, 15)
            return rule
        case .low: rule.threshold = clamp(rule.threshold, 60, 100)
        case .high: rule.threshold = clamp(rule.threshold, 160, 400)
        case .notLooping, .pumpFailure: break
        }
        rule.repeat = rule.repeat <= 0 ? 0 : clamp(rule.repeat, 5, 120)
        rule.quiet = clamp(rule.quiet, 5, 240)
        return rule
    }

    var json: [String: Any] {
        ["kind": kind.rawValue, "isOn": isOn, "threshold": (threshold * 10).rounded() / 10, "delay": delay, "repeat": self.repeat, "quiet": quiet]
    }
}

struct LoopAlertDelivery: Codable, Equatable {
    var receive: Bool
    var sound: LoopAlertSound

    /// What a LoopFollow phone gets until its owner chooses otherwise.
    static func followerDefault(_ kind: LoopAlertKind) -> LoopAlertDelivery {
        LoopAlertDelivery(receive: true, sound: kind == .high ? .day : .always)
    }
}

/// The night window, in minutes after local midnight.
struct LoopAlertNight: Codable, Equatable {
    var start: Int
    var end: Int

    static let `default` = LoopAlertNight(start: 22 * 60, end: 7 * 60)

    func contains(_ date: Date, calendar: Calendar = .current) -> Bool {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        let minute = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        if start == end { return false }
        return start < end ? (minute >= start && minute < end) : (minute >= start || minute < end)
    }
}

/// This phone's choices, kept here and sent to Loop in the subscription.
struct LoopAlertSettings: Codable, Equatable {
    /// «Bruk varsler fra Loop».
    var isOn: Bool = false
    /// The name others see when this phone acknowledges («Julia har sett det»).
    var person: String = ""
    var night: LoopAlertNight = .default
    var delivery: [String: LoopAlertDelivery] = Dictionary(uniqueKeysWithValues: LoopAlertKind.allCases.map { ($0.rawValue, LoopAlertDelivery.followerDefault($0)) })
    /// LoopFollow's own check: a notification when no new reading has come for `noDataMinutes`.
    var noDataIsOn: Bool = true
    var noDataMinutes: Int = 20
    var noDataSound: LoopAlertSound = .always
    /// Stays the same for this install; the subscription's id is made from it.
    var installID: String = UUID().uuidString
    /// Whether the old alarms Loop's alerts replace are turned off now.
    var alarmsReplaced: Bool = false
    /// The old alarms that were on when Loop's alerts took over, turned on again when they stop.
    var replacedAlarmIDs: [UUID] = []

    static let `default` = LoopAlertSettings()

    func delivery(for kind: LoopAlertKind) -> LoopAlertDelivery {
        delivery[kind.rawValue] ?? .followerDefault(kind)
    }

    mutating func setDelivery(_ value: LoopAlertDelivery, for kind: LoopAlertKind) {
        delivery[kind.rawValue] = value
    }

    /// The person's name, or the phone's name when none is set.
    func personName(deviceName: String) -> String {
        let trimmed = person.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? deviceName : trimmed
    }

    enum CodingKeys: String, CodingKey {
        case isOn, person, night, delivery, noDataIsOn, noDataMinutes, noDataSound, installID, alarmsReplaced, replacedAlarmIDs
    }

    init() {}

    /// Missing keys keep their defaults, so a later field never loses what is stored.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = LoopAlertSettings()
        isOn = (try? c.decodeIfPresent(Bool.self, forKey: .isOn)) ?? d.isOn
        person = (try? c.decodeIfPresent(String.self, forKey: .person)) ?? d.person
        night = (try? c.decodeIfPresent(LoopAlertNight.self, forKey: .night)) ?? d.night
        delivery = (try? c.decodeIfPresent([String: LoopAlertDelivery].self, forKey: .delivery)) ?? d.delivery
        noDataIsOn = (try? c.decodeIfPresent(Bool.self, forKey: .noDataIsOn)) ?? d.noDataIsOn
        noDataMinutes = (try? c.decodeIfPresent(Int.self, forKey: .noDataMinutes)) ?? d.noDataMinutes
        noDataSound = (try? c.decodeIfPresent(LoopAlertSound.self, forKey: .noDataSound)) ?? d.noDataSound
        installID = (try? c.decodeIfPresent(String.self, forKey: .installID)) ?? d.installID
        alarmsReplaced = (try? c.decodeIfPresent(Bool.self, forKey: .alarmsReplaced)) ?? false
        replacedAlarmIDs = (try? c.decodeIfPresent([UUID].self, forKey: .replacedAlarmIDs)) ?? []
    }
}

// MARK: - Nightscout documents and messages

enum LoopAlertNightscout {
    static let subscriptionType = "loopAlertSubscription"
    static let stateType = "loopAlertState"
    static let stateID = "6c6f6f70616c657274733031"
    static let ackEventType = "Alert Ack"
    static let settingsEventType = "Alert Settings"
    /// Nightscout up to 15.0.6 can't replace a document stored under another `created_at`.
    static let fixedCreatedAt = "2026-01-01T00:00:00.000Z"

    /// Whether a food document is one of these, and never a food.
    static func isAlertDocument(_ raw: [String: Any]) -> Bool {
        guard let type = raw["type"] as? String else { return false }
        return type == subscriptionType || type == stateType
    }

    /// "a1e75b" + the first 18 hex characters of SHA-256 of the install id: 24 hex, a valid ObjectId.
    static func subscriptionID(installID: String) -> String {
        let hash = SHA256.hash(data: Data(installID.utf8)).map { String(format: "%02x", $0) }.joined()
        return "a1e75b" + hash.prefix(18)
    }

    static func iso(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }

    static func subscription(settings: LoopAlertSettings, person: String, push: String, now: Date) -> [String: Any] {
        var delivery: [String: Any] = [:]
        for kind in LoopAlertKind.allCases {
            let value = settings.delivery(for: kind)
            delivery[kind.rawValue] = ["receive": value.receive, "sound": value.sound.rawValue]
        }
        return [
            "_id": subscriptionID(installID: settings.installID),
            "type": subscriptionType,
            "version": 1,
            "person": person,
            "created_at": fixedCreatedAt,
            "updatedAt": iso(now),
            "night": ["start": settings.night.start, "end": settings.night.end],
            "delivery": delivery,
            "push": push,
        ]
    }

    /// What decides whether the subscription must be sent again: everything but the time and the
    /// encrypted part's random nonce, plus what is encrypted.
    static func fingerprint(settings: LoopAlertSettings, person: String, info: ReturnNotificationInfo) -> String {
        var parts = [settings.installID, person, "\(settings.night.start)-\(settings.night.end)"]
        for kind in LoopAlertKind.allCases {
            let value = settings.delivery(for: kind)
            parts.append("\(kind.rawValue):\(value.receive):\(value.sound.rawValue)")
        }
        parts += [info.deviceToken, info.bundleId, info.teamId, info.keyId, "\(info.productionEnvironment)", info.apnsKey]
        return SHA256.hash(data: Data(parts.joined(separator: "|").utf8)).map { String(format: "%02x", $0) }.joined()
    }

    static func ack(alertID: String, kind: String, by: String, now: Date) -> [String: Any] {
        [
            "eventType": ackEventType,
            "created_at": iso(now),
            "enteredBy": "LoopFollow",
            "alertID": alertID,
            "kind": kind,
            "by": by,
        ]
    }

    static func settingsMessage(rules: [LoopAlertRule], by: String, now: Date) -> [String: Any] {
        [
            "eventType": settingsEventType,
            "created_at": iso(now),
            "enteredBy": "LoopFollow",
            "by": by,
            "rules": rules.map(\.json),
        ]
    }
}

// MARK: - Encryption of this phone's push address

/// The subscription carries this app's push address (device token and APNs key) encrypted, so
/// whoever can read Nightscout can't use it. AES-GCM, nonce (12) + ciphertext + tag (16), base64,
/// keyed with SHA-256 of UTF-8 `"loop-alerts:" + secret`, where `secret` is the `secret` in
/// Loop's QR code (in Loop: the keychain password for service `OTPSecretKeyService`).
enum LoopAlertCrypto {
    static func keyData(secret: String) -> Data {
        Data(SHA256.hash(data: Data(("loop-alerts:" + secret).utf8)))
    }

    static func seal(_ plaintext: Data, secret: String, nonce: AES.GCM.Nonce = AES.GCM.Nonce()) throws -> String {
        let box = try AES.GCM.seal(plaintext, using: SymmetricKey(data: keyData(secret: secret)), nonce: nonce)
        return (Data(nonce) + box.ciphertext + box.tag).base64EncodedString()
    }

    static func open(_ base64: String, secret: String) throws -> Data {
        guard let combined = Data(base64Encoded: base64), combined.count > 28 else { throw CocoaError(.coderReadCorrupt) }
        let box = try AES.GCM.SealedBox(
            nonce: AES.GCM.Nonce(data: combined.prefix(12)),
            ciphertext: combined.dropFirst(12).dropLast(16),
            tag: combined.suffix(16)
        )
        return try AES.GCM.open(box, using: SymmetricKey(data: keyData(secret: secret)))
    }

    static func encrypt(_ info: ReturnNotificationInfo, secret: String) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try seal(encoder.encode(info), secret: secret)
    }

    static func decrypt(_ base64: String, secret: String) throws -> ReturnNotificationInfo {
        try JSONDecoder().decode(ReturnNotificationInfo.self, from: open(base64, secret: secret))
    }
}

// MARK: - The state Loop keeps in Nightscout

struct LoopAlertState: Equatable {
    struct Episode: Equatable, Identifiable {
        var id: String
        var kind: LoopAlertKind?
        var kindName: String
        var startedAt: Date?
        var endedAt: Date?
        var glucose: Double?
        var latestGlucose: Double?
        var pushes: Int
        var lastPushAt: Date?
        var ackAt: Date?
        var ackBy: String?
        var quietUntil: Date?

        var isOpen: Bool { endedAt == nil }
    }

    struct Subscriber: Equatable, Identifiable {
        var id: String
        var person: String
        var lastPushAt: Date?
        var lastStatus: Int?
        var error: String?
    }

    /// Loop's master switch «Varsler»: off, Loop evaluates and sends nothing.
    var enabled: Bool
    var updatedAt: Date?
    var rules: [LoopAlertRule]
    var loopPhonePerson: String?
    var episodes: [Episode]
    var subscribers: [Subscriber]

    init(enabled: Bool, updatedAt: Date? = nil, rules: [LoopAlertRule], loopPhonePerson: String? = nil, episodes: [Episode] = [], subscribers: [Subscriber] = []) {
        self.enabled = enabled
        self.updatedAt = updatedAt
        self.rules = rules
        self.loopPhonePerson = loopPhonePerson
        self.episodes = episodes
        self.subscribers = subscribers
    }

    /// Reads Loop's document; unknown or broken parts are left out, never the whole.
    init?(document raw: [String: Any]) {
        guard raw["type"] as? String == LoopAlertNightscout.stateType else { return nil }
        func date(_ value: Any?) -> Date? { (value as? String).flatMap(NightscoutUtils.parseDate) }
        func number(_ value: Any?) -> Double? {
            if let n = value as? NSNumber { return n.doubleValue }
            if let s = value as? String { return Double(s) }
            return nil
        }
        enabled = (raw["enabled"] as? Bool) ?? false
        updatedAt = date(raw["updatedAt"])
        let rawRules = (raw["rules"] as? [[String: Any]]) ?? []
        var rules: [LoopAlertRule] = []
        for kind in LoopAlertKind.allCases {
            if let r = rawRules.first(where: { $0["kind"] as? String == kind.rawValue }) {
                let base = LoopAlertRule.default(kind)
                rules.append(LoopAlertRule(
                    kind: kind,
                    isOn: (r["isOn"] as? Bool) ?? base.isOn,
                    threshold: number(r["threshold"]) ?? base.threshold,
                    delay: number(r["delay"]).map { Int($0) } ?? base.delay,
                    repeat: number(r["repeat"]).map { Int($0) } ?? base.repeat,
                    quiet: number(r["quiet"]).map { Int($0) } ?? base.quiet
                ))
            } else {
                rules.append(.default(kind))
            }
        }
        self.rules = rules
        loopPhonePerson = (raw["loopPhone"] as? [String: Any])?["person"] as? String
        episodes = ((raw["episodes"] as? [[String: Any]]) ?? []).compactMap { e in
            guard let id = e["id"] as? String, !id.isEmpty else { return nil }
            let kindName = (e["kind"] as? String) ?? ""
            return Episode(
                id: id,
                kind: LoopAlertKind(rawValue: kindName),
                kindName: kindName,
                startedAt: date(e["startedAt"]),
                endedAt: date(e["endedAt"]),
                glucose: number(e["glucose"]),
                latestGlucose: number(e["latestGlucose"]),
                pushes: number(e["pushes"]).map { Int($0) } ?? 0,
                lastPushAt: date(e["lastPushAt"]),
                ackAt: date(e["ackAt"]),
                ackBy: e["ackBy"] as? String,
                quietUntil: date(e["quietUntil"])
            )
        }
        subscribers = ((raw["subscribers"] as? [[String: Any]]) ?? []).compactMap { s in
            guard let id = s["id"] as? String else { return nil }
            return Subscriber(
                id: id,
                person: (s["person"] as? String) ?? "",
                lastPushAt: date(s["lastPushAt"]),
                lastStatus: number(s["lastStatus"]).map { Int($0) },
                error: s["error"] as? String
            )
        }
    }

    static func find(in foods: [[String: Any]]) -> LoopAlertState? {
        foods.first { ($0["_id"] as? String) == LoopAlertNightscout.stateID && $0["type"] as? String == LoopAlertNightscout.stateType }
            .flatMap(LoopAlertState.init(document:))
            ?? foods.lazy.compactMap(LoopAlertState.init(document:)).first
    }

    func rule(_ kind: LoopAlertKind) -> LoopAlertRule {
        rules.first { $0.kind == kind } ?? .default(kind)
    }

    /// The open episode to show: the most severe first, then the newest.
    var openEpisode: Episode? {
        let order: [LoopAlertKind] = [.urgentLow, .pumpFailure, .low, .notLooping, .high]
        return episodes.filter(\.isOpen).min { a, b in
            let ia = a.kind.flatMap { order.firstIndex(of: $0) } ?? order.count
            let ib = b.kind.flatMap { order.firstIndex(of: $0) } ?? order.count
            if ia != ib { return ia < ib }
            return (a.startedAt ?? .distantPast) > (b.startedAt ?? .distantPast)
        }
    }
}

// MARK: - A push from Loop

struct LoopAlertPush: Equatable {
    enum State: String {
        case firing
        case acknowledged
        case ended
    }

    var id: String
    var kind: String
    var state: State
    var by: String?

    init?(userInfo: [AnyHashable: Any]) {
        guard let raw = userInfo["loopAlert"] as? [String: Any],
              let id = raw["id"] as? String, !id.isEmpty,
              let state = (raw["state"] as? String).flatMap(State.init(rawValue:))
        else { return nil }
        self.id = id
        kind = (raw["kind"] as? String) ?? ""
        self.state = state
        by = raw["by"] as? String
    }
}

// MARK: - The old alarms Loop's alerts replace

enum LoopAlertTakeover {
    /// Old alarm types that Loop's alerts (or the no-data check) now cover. Urgent low alarms are
    /// low alarms with a lower threshold.
    static let replacedTypes: Set<AlarmType> = [.low, .high, .notLooping, .missedReading, .pumpFailure]

    /// Turns the replaced alarms off and returns which were on, to turn them on again later.
    static func disable(_ alarms: [Alarm]) -> (alarms: [Alarm], turnedOff: [UUID]) {
        var alarms = alarms
        var turnedOff: [UUID] = []
        for index in alarms.indices where replacedTypes.contains(alarms[index].type) && alarms[index].isEnabled {
            alarms[index].isEnabled = false
            turnedOff.append(alarms[index].id)
        }
        return (alarms, turnedOff)
    }

    /// Turns on again the alarms that were on before; ones deleted meanwhile are gone.
    static func restore(_ alarms: [Alarm], ids: [UUID]) -> [Alarm] {
        var alarms = alarms
        let set = Set(ids)
        for index in alarms.indices where set.contains(alarms[index].id) {
            alarms[index].isEnabled = true
        }
        return alarms
    }
}
