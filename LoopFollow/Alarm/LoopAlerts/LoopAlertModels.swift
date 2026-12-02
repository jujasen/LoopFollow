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
    // The order everywhere (contract: alerts v2).
    case urgentLow
    case low
    case fallingFast
    case high
    case notLooping
    case pumpFailure

    var id: String { rawValue }

    /// Whether the rule has a glucose threshold.
    var hasThreshold: Bool {
        switch self {
        case .urgentLow, .low, .fallingFast, .high: return true
        case .notLooping, .pumpFailure: return false
        }
    }

    /// Lows dominate: an old «sound» becomes «critical» for these.
    var isLow: Bool { self == .urgentLow || self == .low }

    /// The melody Loop's push carries for this kind, shipped in `Loop Alert Sounds`.
    var melody: String {
        switch self {
        case .urgentLow: return "loop-urgent-low.caf"
        case .low: return "loop-low.caf"
        case .fallingFast: return "loop-falling.caf"
        case .high: return "loop-high.caf"
        case .notLooping, .pumpFailure: return "loop-attention.caf"
        }
    }

    /// The order of the card: the most severe first.
    static let severityOrder: [LoopAlertKind] = [.urgentLow, .pumpFailure, .low, .fallingFast, .notLooping, .high]
}

/// How this phone gets one kind, by day or by night (contract: alerts v2 §1).
enum LoopAlertLevel: String, Codable, CaseIterable, Identifiable {
    /// A critical alert with the melody: gets through silent and Focus, like Dexcom's. Needs Apple's
    /// critical-alerts entitlement; without it iOS plays it as an ordinary notification with sound.
    case critical
    /// A notification with the melody; silent when the phone is on silent.
    case sound
    /// A notification without sound.
    case silent
    /// No notification on this phone.
    case off

    var id: String { rawValue }

    /// critical or sound: the push carries the melody.
    var hasSound: Bool { self == .critical || self == .sound }

    /// A level from a document or stored settings; "alarm" (test data of an earlier draft) is read
    /// as critical.
    static func parse(_ raw: String?) -> LoopAlertLevel? {
        guard let raw else { return nil }
        return raw == "alarm" ? .critical : LoopAlertLevel(rawValue: raw)
    }

    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        guard let level = Self.parse(raw) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Unknown level \(raw)"))
        }
        self = level
    }
}

/// The v1 sound choice, still written for an older Loop and read from older documents.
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
    /// mg/dL per minute; only falling fast uses it (nil = not used).
    var rate: Double? = nil

    var id: String { kind.rawValue }

    /// Falling fast at any glucose level: the threshold at its top.
    static let fallingFastAnyLevel: Double = 400
    /// The fall rates offered, as Dexcom's fall rate alert (mg/dL per minute).
    static let fallingFastRates: [Double] = [2, 2.5, 3]

    static func `default`(_ kind: LoopAlertKind) -> LoopAlertRule {
        switch kind {
        case .urgentLow: return LoopAlertRule(kind: kind, isOn: true, threshold: 54, delay: 0, repeat: 5, quiet: 15)
        case .low: return LoopAlertRule(kind: kind, isOn: true, threshold: 70, delay: 0, repeat: 15, quiet: 30)
        case .fallingFast: return LoopAlertRule(kind: kind, isOn: true, threshold: 180, delay: 0, repeat: 0, quiet: 60, rate: 3)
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
        case .fallingFast:
            rule.threshold = clamp(rule.threshold, 100, 400)
            rule.rate = clamp(rule.rate ?? 3, 1.5, 4)
            rule.delay = 0
        case .high: rule.threshold = clamp(rule.threshold, 160, 400)
        case .notLooping, .pumpFailure: break
        }
        rule.repeat = rule.repeat <= 0 ? 0 : clamp(rule.repeat, 5, 120)
        rule.quiet = clamp(rule.quiet, 5, 240)
        return rule
    }

    var json: [String: Any] {
        var json: [String: Any] = ["kind": kind.rawValue, "isOn": isOn, "threshold": (threshold * 10).rounded() / 10, "delay": delay, "repeat": self.repeat, "quiet": quiet]
        if let rate { json["rate"] = (rate * 100).rounded() / 100 }
        return json
    }

    /// One rule from Loop's document; nil for a kind this app doesn't know. Missing or broken
    /// fields take the defaults, so one odd field never drops the rule, nor the list.
    init?(json r: [String: Any]) {
        guard let kind = (r["kind"] as? String).flatMap(LoopAlertKind.init(rawValue:)) else { return nil }
        func number(_ value: Any?) -> Double? {
            if let n = value as? NSNumber { return n.doubleValue }
            if let s = value as? String { return Double(s) }
            return nil
        }
        let base = LoopAlertRule.default(kind)
        self.init(
            kind: kind,
            isOn: (r["isOn"] as? Bool) ?? base.isOn,
            threshold: number(r["threshold"]) ?? base.threshold,
            delay: number(r["delay"]).map { Int($0) } ?? base.delay,
            repeat: number(r["repeat"]).map { Int($0) } ?? base.repeat,
            quiet: number(r["quiet"]).map { Int($0) } ?? base.quiet,
            rate: number(r["rate"]) ?? base.rate
        )
    }

    init(kind: LoopAlertKind, isOn: Bool, threshold: Double, delay: Int, repeat: Int, quiet: Int, rate: Double? = nil) {
        self.kind = kind
        self.isOn = isOn
        self.threshold = threshold
        self.delay = delay
        self.repeat = `repeat`
        self.quiet = quiet
        self.rate = rate
    }

    /// Reads a list rule by rule: an unknown kind or a broken entry skips that rule only.
    static func list(_ raw: Any?) -> [LoopAlertRule] {
        ((raw as? [Any]) ?? []).compactMap { ($0 as? [String: Any]).flatMap(LoopAlertRule.init(json:)) }
    }
}

/// What this phone gets for one kind: a level by day and one by night.
struct LoopAlertDelivery: Codable, Equatable {
    var day: LoopAlertLevel
    var night: LoopAlertLevel

    init(day: LoopAlertLevel, night: LoopAlertLevel) {
        self.day = day
        self.night = night
    }

    /// What a LoopFollow phone gets until its owner chooses otherwise.
    static func followerDefault(_ kind: LoopAlertKind) -> LoopAlertDelivery {
        switch kind {
        case .urgentLow, .low: return LoopAlertDelivery(day: .critical, night: .critical)
        case .high: return LoopAlertDelivery(day: .sound, night: .silent)
        case .fallingFast, .notLooping, .pumpFailure: return LoopAlertDelivery(day: .sound, night: .sound)
        }
    }

    func level(night isNight: Bool) -> LoopAlertLevel { isNight ? night : day }

    var isOff: Bool { day == .off && night == .off }
    var usesCritical: Bool { day == .critical || night == .critical }

    // MARK: v1 fields, still written for an older Loop

    /// `receive`: anything but off, by day or by night.
    var legacyReceive: Bool { day != .off || night != .off }

    /// `sound`: always when both have a melody, day when only the day has, else never.
    var legacySound: LoopAlertSound {
        if day.hasSound, night.hasSound { return .always }
        if day.hasSound { return .day }
        return .never
    }

    /// The v1 fields as v2 levels; lows become critical where they had sound.
    static func legacy(receive: Bool, sound: LoopAlertSound, kind: LoopAlertKind) -> LoopAlertDelivery {
        var value: LoopAlertDelivery
        if !receive {
            value = LoopAlertDelivery(day: .off, night: .off)
        } else {
            switch sound {
            case .always: value = LoopAlertDelivery(day: .sound, night: .sound)
            case .day: value = LoopAlertDelivery(day: .sound, night: .silent)
            case .never: value = LoopAlertDelivery(day: .silent, night: .silent)
            }
        }
        if kind.isLow {
            if value.day == .sound { value.day = .critical }
            if value.night == .sound { value.night = .critical }
        }
        return value
    }

    /// A delivery as a document (or this app's own storage) holds it: `day`/`night` when present,
    /// otherwise the v1 `receive`/`sound`. Nil when neither can be read.
    static func read(_ raw: [String: Any], kind: LoopAlertKind) -> LoopAlertDelivery? {
        if let day = LoopAlertLevel.parse(raw["day"] as? String),
           let night = LoopAlertLevel.parse(raw["night"] as? String)
        {
            return LoopAlertDelivery(day: day, night: night)
        }
        let receive = raw["receive"] as? Bool
        let sound = (raw["sound"] as? String).flatMap(LoopAlertSound.init(rawValue:))
        guard receive != nil || sound != nil else { return nil }
        return legacy(receive: receive ?? true, sound: sound ?? .always, kind: kind)
    }

    /// The subscription's entry: v2 levels and the v1 fields an older Loop reads.
    var json: [String: Any] {
        ["day": day.rawValue, "night": night.rawValue, "receive": legacyReceive, "sound": legacySound.rawValue]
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
    /// The no-data notification by day and night: sound or silent (it is a plain notification).
    var noDataDelivery: LoopAlertDelivery = .noDataDefault
    /// v1's choice for the no-data check, kept in step with `noDataDelivery` so an older build reads it.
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

    /// This phone's level for a kind at a time, by the night window.
    func level(for kind: LoopAlertKind, at date: Date = Date(), calendar: Calendar = .current) -> LoopAlertLevel {
        delivery(for: kind).level(night: night.contains(date, calendar: calendar))
    }

    /// Whether any kind is on Critical by day or by night (critical alerts are then asked for).
    var usesCritical: Bool { isOn && LoopAlertKind.allCases.contains { delivery(for: $0).usesCritical } }

    mutating func setNoData(_ value: LoopAlertDelivery) {
        noDataDelivery = value
        noDataSound = value.legacySound
    }

    /// The person's name, or the phone's name when none is set.
    func personName(deviceName: String) -> String {
        let trimmed = person.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? deviceName : trimmed
    }

    enum CodingKeys: String, CodingKey {
        case isOn, person, night, delivery, noDataIsOn, noDataMinutes, noDataDelivery, noDataSound, installID, alarmsReplaced, replacedAlarmIDs
    }

    init() {}

    /// Missing keys keep their defaults, so a later field never loses what is stored. A v1
    /// delivery (receive + sound) is read as levels, lows as critical.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = LoopAlertSettings()
        isOn = (try? c.decodeIfPresent(Bool.self, forKey: .isOn)) ?? d.isOn
        person = (try? c.decodeIfPresent(String.self, forKey: .person)) ?? d.person
        night = (try? c.decodeIfPresent(LoopAlertNight.self, forKey: .night)) ?? d.night
        let stored = (try? c.decodeIfPresent([String: StoredDelivery].self, forKey: .delivery)) ?? nil
        if let stored {
            var delivery: [String: LoopAlertDelivery] = [:]
            for kind in LoopAlertKind.allCases {
                delivery[kind.rawValue] = stored[kind.rawValue]?.delivery(kind: kind) ?? .followerDefault(kind)
            }
            self.delivery = delivery
        } else {
            delivery = d.delivery
        }
        noDataIsOn = (try? c.decodeIfPresent(Bool.self, forKey: .noDataIsOn)) ?? d.noDataIsOn
        noDataMinutes = (try? c.decodeIfPresent(Int.self, forKey: .noDataMinutes)) ?? d.noDataMinutes
        noDataSound = (try? c.decodeIfPresent(LoopAlertSound.self, forKey: .noDataSound)) ?? d.noDataSound
        if let value = (try? c.decodeIfPresent(LoopAlertDelivery.self, forKey: .noDataDelivery)) ?? nil {
            noDataDelivery = value
        } else {
            noDataDelivery = .noData(legacy: noDataSound)
        }
        installID = (try? c.decodeIfPresent(String.self, forKey: .installID)) ?? d.installID
        alarmsReplaced = (try? c.decodeIfPresent(Bool.self, forKey: .alarmsReplaced)) ?? false
        replacedAlarmIDs = (try? c.decodeIfPresent([UUID].self, forKey: .replacedAlarmIDs)) ?? []
    }

    /// A stored delivery in either shape; unknown values are read as missing.
    private struct StoredDelivery: Decodable {
        var day: String?
        var night: String?
        var receive: Bool?
        var sound: String?

        func delivery(kind: LoopAlertKind) -> LoopAlertDelivery? {
            var raw: [String: Any] = [:]
            raw["day"] = day
            raw["night"] = night
            raw["receive"] = receive
            raw["sound"] = sound
            return LoopAlertDelivery.read(raw, kind: kind)
        }
    }
}

extension LoopAlertDelivery {
    static let noDataDefault = LoopAlertDelivery(day: .sound, night: .sound)

    /// v1's no-data sound as levels.
    static func noData(legacy sound: LoopAlertSound) -> LoopAlertDelivery {
        switch sound {
        case .always: return LoopAlertDelivery(day: .sound, night: .sound)
        case .day: return LoopAlertDelivery(day: .sound, night: .silent)
        case .never: return LoopAlertDelivery(day: .silent, night: .silent)
        }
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

    /// Loop's settings history (contract: settings history v1) lives in the same collection.
    static let settingsHistoryType = "loopSettingsHistory"

    /// Whether a food document is one of Loop's own (alerts, settings history), and never a food.
    static func isAlertDocument(_ raw: [String: Any]) -> Bool {
        guard let type = raw["type"] as? String else { return false }
        return type == subscriptionType || type == stateType || type == settingsHistoryType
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

    /// `criticalReady`: iOS lets critical alerts through on this phone (Apple's entitlement and the
    /// user's permission), so Loop knows a critical push really gets through silent mode.
    static func subscription(settings: LoopAlertSettings, person: String, push: String, now: Date, criticalReady: Bool = false) -> [String: Any] {
        var delivery: [String: Any] = [:]
        for kind in LoopAlertKind.allCases {
            delivery[kind.rawValue] = settings.delivery(for: kind).json
        }
        return [
            "_id": subscriptionID(installID: settings.installID),
            "type": subscriptionType,
            "version": 2,
            "person": person,
            "created_at": fixedCreatedAt,
            "updatedAt": iso(now),
            "night": ["start": settings.night.start, "end": settings.night.end],
            "delivery": delivery,
            "push": push,
            "criticalReady": criticalReady,
        ]
    }

    /// What decides whether the subscription must be sent again: everything but the time and the
    /// encrypted part's random nonce, plus what is encrypted.
    static func fingerprint(settings: LoopAlertSettings, person: String, info: ReturnNotificationInfo, criticalReady: Bool = false) -> String {
        var parts = ["v2", settings.installID, person, "\(settings.night.start)-\(settings.night.end)", "criticalReady:\(criticalReady)"]
        for kind in LoopAlertKind.allCases {
            let value = settings.delivery(for: kind)
            parts.append("\(kind.rawValue):\(value.day.rawValue):\(value.night.rawValue)")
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
    /// The kinds Loop's document has a rule for: a kind it lacks is one this Loop doesn't know yet,
    /// and is never sent to it.
    var knownKinds: Set<LoopAlertKind>

    init(enabled: Bool, updatedAt: Date? = nil, rules: [LoopAlertRule], loopPhonePerson: String? = nil, episodes: [Episode] = [], subscribers: [Subscriber] = []) {
        self.enabled = enabled
        self.updatedAt = updatedAt
        self.rules = rules
        knownKinds = Set(rules.map(\.kind))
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
        let found = LoopAlertRule.list(raw["rules"])
        knownKinds = Set(found.map(\.kind))
        rules = LoopAlertKind.allCases.map { kind in found.first { $0.kind == kind } ?? .default(kind) }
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
        let order = LoopAlertKind.severityOrder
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
    /// This phone's level now, as Loop decided it (v2); nil from an older Loop.
    var level: LoopAlertLevel?
    /// The melody in `aps.sound`: a file name, or for a critical alert `{critical, name, volume}`.
    var melody: String?
    /// `aps.sound` asks for a critical alert.
    var isCriticalSound: Bool = false
    /// The alert text again; falls back to the notification's.
    var title: String?
    var body: String?

    init(id: String, kind: String, state: State, by: String? = nil, level: LoopAlertLevel? = nil, title: String? = nil, body: String? = nil) {
        self.id = id
        self.kind = kind
        self.state = state
        self.by = by
        self.level = level
        self.title = title
        self.body = body
    }

    init?(userInfo: [AnyHashable: Any]) {
        guard let raw = userInfo["loopAlert"] as? [String: Any],
              let id = raw["id"] as? String, !id.isEmpty,
              let state = (raw["state"] as? String).flatMap(State.init(rawValue:))
        else { return nil }
        self.id = id
        kind = (raw["kind"] as? String) ?? ""
        self.state = state
        by = raw["by"] as? String
        level = LoopAlertLevel.parse(raw["level"] as? String)
        let aps = userInfo["aps"] as? [String: Any]
        if let sound = aps?["sound"] as? [String: Any] {
            melody = sound["name"] as? String
            isCriticalSound = (sound["critical"] as? NSNumber)?.boolValue ?? false
        } else {
            melody = aps?["sound"] as? String
        }
        let alert = aps?["alert"] as? [String: Any]
        title = (raw["title"] as? String) ?? (alert?["title"] as? String)
        body = (raw["body"] as? String) ?? (alert?["body"] as? String)
    }

    var alertKind: LoopAlertKind? { LoopAlertKind(rawValue: kind) }
}

// MARK: - Confirmations not yet in Nightscout

/// A tap that confirmed an episode, kept until Nightscout has taken it (contract: alerts v2 §4).
struct LoopAlertPendingAck: Codable, Equatable {
    var alertID: String
    var kind: String
    var by: String
    /// When the tap was: the ack's `created_at`, so Loop sees when it was seen.
    var at: Date
}

/// The persisted queue of unsent confirmations: one per episode, dropped after Loop stops looking
/// (it reads acks of the last 6 hours).
struct LoopAlertAckQueue: Codable, Equatable {
    static let maximumAge: TimeInterval = 6 * 3600

    private(set) var items: [LoopAlertPendingAck] = []

    var isEmpty: Bool { items.isEmpty }

    /// Adds a tap; a second tap on the same episode keeps the first time.
    mutating func add(_ ack: LoopAlertPendingAck) {
        guard !items.contains(where: { $0.alertID == ack.alertID }) else { return }
        items.append(ack)
    }

    mutating func remove(alertID: String) {
        items.removeAll { $0.alertID == alertID }
    }

    /// What is still worth sending now, oldest first.
    mutating func prune(now: Date) {
        items.removeAll { now.timeIntervalSince($0.at) > Self.maximumAge || $0.at > now.addingTimeInterval(3600) }
    }

    func contains(alertID: String) -> Bool {
        items.contains { $0.alertID == alertID }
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
