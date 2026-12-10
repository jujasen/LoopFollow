// LoopFollow
// LoopAlertTests.swift

import CryptoKit
import Foundation
@testable import LoopFollow
import Testing

/// Alerts from Loop as LoopFollow sees them: the sign-up it puts in Nightscout, the encryption
/// Loop must undo, the acknowledgement and rules it sends, Loop's state document, and the old
/// alarms it turns off and on again.
struct LoopAlertTests {
    private static let now = Date(timeIntervalSince1970: 1_795_000_000)

    private static func iso(_ date: Date) -> String { LoopAlertNightscout.iso(date) }

    // MARK: Encryption (Loop's test uses the same vector)

    @Test func keyIsSHA256OfPrefixedSecret() {
        let key = LoopAlertCrypto.keyData(secret: "JBSWY3DPEHPK3PXP")
        #expect(key.map { String(format: "%02x", $0) }.joined() == "39663f0628aa9e17e51192a8cbdab605840acc05336edabd6f2434ccb4fb9f17")
    }

    @Test func fixedNonceGivesFixedVector() throws {
        let nonce = try AES.GCM.Nonce(data: Data((0 ..< 12).map { UInt8($0) }))
        let sealed = try LoopAlertCrypto.seal(Data("{\"device_token\":\"abc\"}".utf8), secret: "JBSWY3DPEHPK3PXP", nonce: nonce)
        #expect(sealed == "AAECAwQFBgcICQoLxugaMX4wpIvb7L9QFmA9W1ZgDysYhF1kNP9eYO7kTVcsPM3eMYs=")
        let opened = try LoopAlertCrypto.open(sealed, secret: "JBSWY3DPEHPK3PXP")
        #expect(String(decoding: opened, as: UTF8.self) == "{\"device_token\":\"abc\"}")
    }

    @Test func returnInfoRoundTripsWithLoopsKeys() throws {
        let info = ReturnNotificationInfo(productionEnvironment: true, deviceToken: "dt", bundleId: "com.x.LoopFollow", teamId: "TEAM", keyId: "KEY", apnsKey: "-----BEGIN PRIVATE KEY-----\nabc\n-----END PRIVATE KEY-----")
        let sealed = try LoopAlertCrypto.encrypt(info, secret: "S")
        let json = try JSONSerialization.jsonObject(with: LoopAlertCrypto.open(sealed, secret: "S")) as? [String: Any]
        #expect(json?["device_token"] as? String == "dt")
        #expect(json?["production_environment"] as? Bool == true)
        #expect(json?["apns_key"] as? String == info.apnsKey)
        #expect(try LoopAlertCrypto.decrypt(sealed, secret: "S") == info)
        #expect(throws: (any Error).self) { try LoopAlertCrypto.open(sealed, secret: "wrong") }
    }

    // MARK: Sign-up

    @Test func subscriptionIdIsAValidObjectId() {
        let id = LoopAlertNightscout.subscriptionID(installID: "install-1")
        #expect(id.count == 24)
        #expect(id.hasPrefix("a1e75b"))
        #expect(id.allSatisfy { $0.isHexDigit })
        #expect(id == LoopAlertNightscout.subscriptionID(installID: "install-1"))
        #expect(id != LoopAlertNightscout.subscriptionID(installID: "install-2"))
    }

    @Test func subscriptionDocument() throws {
        var settings = LoopAlertSettings()
        settings.installID = "install-1"
        settings.setDelivery(LoopAlertDelivery(day: .off, night: .off), for: .high)
        settings.setDelivery(LoopAlertDelivery(day: .sound, night: .silent), for: .notLooping)
        let doc = LoopAlertNightscout.subscription(settings: settings, person: "Julia", push: "BLOB", now: Self.now, criticalReady: true)
        #expect(doc["_id"] as? String == LoopAlertNightscout.subscriptionID(installID: "install-1"))
        #expect(doc["type"] as? String == "loopAlertSubscription")
        #expect(doc["version"] as? Int == 2)
        #expect(doc["person"] as? String == "Julia")
        #expect(doc["created_at"] as? String == "2026-01-01T00:00:00.000Z")
        #expect(doc["updatedAt"] as? String == Self.iso(Self.now))
        #expect(doc["push"] as? String == "BLOB")
        #expect(doc["criticalReady"] as? Bool == true)
        #expect(doc["alarmReady"] == nil)
        #expect(doc["name"] == nil && doc["carbs"] == nil)
        let night = try #require(doc["night"] as? [String: Int])
        #expect(night == ["start": 1320, "end": 420])
        let delivery = try #require(doc["delivery"] as? [String: [String: Any]])
        #expect(Set(delivery.keys) == ["urgentLow", "low", "fallingFast", "high", "notLooping", "pumpFailure"])
        // v2 levels and the v1 fields for an older Loop.
        #expect(delivery["high"]?["day"] as? String == "off")
        #expect(delivery["high"]?["night"] as? String == "off")
        #expect(delivery["high"]?["receive"] as? Bool == false)
        #expect(delivery["high"]?["sound"] as? String == "never")
        #expect(delivery["urgentLow"]?["day"] as? String == "critical")
        #expect(delivery["urgentLow"]?["night"] as? String == "critical")
        #expect(delivery["urgentLow"]?["receive"] as? Bool == true)
        #expect(delivery["urgentLow"]?["sound"] as? String == "always")
        #expect(delivery["notLooping"]?["sound"] as? String == "day")
        #expect(delivery["fallingFast"]?["day"] as? String == "sound")
        // Valid JSON for Nightscout.
        _ = try JSONSerialization.data(withJSONObject: doc)
        let notReady = LoopAlertNightscout.subscription(settings: settings, person: "Julia", push: "BLOB", now: Self.now)
        #expect(notReady["criticalReady"] as? Bool == false)
    }

    @Test func followerDefaults() {
        let settings = LoopAlertSettings()
        #expect(settings.delivery(for: .urgentLow) == LoopAlertDelivery(day: .critical, night: .critical))
        #expect(settings.delivery(for: .low) == LoopAlertDelivery(day: .critical, night: .critical))
        #expect(settings.delivery(for: .fallingFast) == LoopAlertDelivery(day: .sound, night: .sound))
        #expect(settings.delivery(for: .high) == LoopAlertDelivery(day: .sound, night: .silent))
        #expect(settings.delivery(for: .notLooping) == LoopAlertDelivery(day: .sound, night: .sound))
        #expect(settings.delivery(for: .pumpFailure) == LoopAlertDelivery(day: .sound, night: .sound))
        #expect(settings.isOn == false)
        #expect(settings.noDataDelivery == LoopAlertDelivery(day: .sound, night: .sound))
    }

    // MARK: Levels

    @Test func levelsWriteTheV1Fields() {
        func legacy(_ day: LoopAlertLevel, _ night: LoopAlertLevel) -> (Bool, LoopAlertSound) {
            let value = LoopAlertDelivery(day: day, night: night)
            return (value.legacyReceive, value.legacySound)
        }
        #expect(legacy(.critical, .critical) == (true, .always))
        #expect(legacy(.critical, .sound) == (true, .always))
        #expect(legacy(.sound, .silent) == (true, .day))
        #expect(legacy(.critical, .off) == (true, .day))
        #expect(legacy(.silent, .sound) == (true, .never))
        #expect(legacy(.silent, .silent) == (true, .never))
        #expect(legacy(.off, .silent) == (true, .never))
        #expect(legacy(.off, .off) == (false, .never))
    }

    @Test func v1FieldsReadAsLevels() {
        #expect(LoopAlertDelivery.legacy(receive: false, sound: .always, kind: .high) == LoopAlertDelivery(day: .off, night: .off))
        #expect(LoopAlertDelivery.legacy(receive: true, sound: .always, kind: .high) == LoopAlertDelivery(day: .sound, night: .sound))
        #expect(LoopAlertDelivery.legacy(receive: true, sound: .day, kind: .notLooping) == LoopAlertDelivery(day: .sound, night: .silent))
        #expect(LoopAlertDelivery.legacy(receive: true, sound: .never, kind: .pumpFailure) == LoopAlertDelivery(day: .silent, night: .silent))
        // Lows dominate: sound becomes critical, silent stays silent.
        #expect(LoopAlertDelivery.legacy(receive: true, sound: .always, kind: .urgentLow) == LoopAlertDelivery(day: .critical, night: .critical))
        #expect(LoopAlertDelivery.legacy(receive: true, sound: .day, kind: .low) == LoopAlertDelivery(day: .critical, night: .silent))
        #expect(LoopAlertDelivery.legacy(receive: true, sound: .never, kind: .low) == LoopAlertDelivery(day: .silent, night: .silent))
        #expect(LoopAlertDelivery.legacy(receive: false, sound: .always, kind: .low) == LoopAlertDelivery(day: .off, night: .off))
        // day/night win over the old fields when present; nothing readable is nil.
        #expect(LoopAlertDelivery.read(["day": "silent", "night": "alarm", "receive": false, "sound": "never"], kind: .high) == LoopAlertDelivery(day: .silent, night: .critical))
        #expect(LoopAlertDelivery.read(["receive": true, "sound": "always"], kind: .low) == LoopAlertDelivery(day: .critical, night: .critical))
        #expect(LoopAlertDelivery.read(["day": "loud", "night": "sound", "sound": "day"], kind: .high) == LoopAlertDelivery(day: .sound, night: .silent))
        #expect(LoopAlertDelivery.read([:], kind: .high) == nil)
    }

    @Test func alarmIsReadAsCritical() throws {
        #expect(LoopAlertLevel.parse("alarm") == .critical)
        #expect(LoopAlertLevel.parse("critical") == .critical)
        #expect(LoopAlertLevel.parse("loud") == nil)
        #expect(LoopAlertDelivery.read(["day": "alarm", "night": "critical"], kind: .low) == LoopAlertDelivery(day: .critical, night: .critical))
        let stored = #"{"isOn":true,"delivery":{"low":{"day":"alarm","night":"sound"}},"noDataDelivery":{"day":"sound","night":"silent"}}"#
        let decoded = try JSONDecoder().decode(LoopAlertSettings.self, from: Data(stored.utf8))
        #expect(decoded.delivery(for: .low) == LoopAlertDelivery(day: .critical, night: .sound))
        #expect(try JSONDecoder().decode(LoopAlertDelivery.self, from: Data(#"{"day":"alarm","night":"off"}"#.utf8)) == LoopAlertDelivery(day: .critical, night: .off))
        // Written back as "critical".
        let json = try #require(String(data: JSONEncoder().encode(LoopAlertDelivery(day: .critical, night: .off)), encoding: .utf8))
        #expect(json.contains("\"critical\""))
        #expect(!json.contains("alarm"))
    }

    @Test func storedV1SettingsMigrate() throws {
        let json = #"""
        {"isOn":true,"person":"Julia","noDataSound":"day","delivery":{
          "urgentLow":{"receive":true,"sound":"always"},
          "low":{"receive":true,"sound":"day"},
          "high":{"receive":false,"sound":"day"},
          "notLooping":{"receive":true,"sound":"never"},
          "pumpFailure":{"receive":true,"sound":"always"},
          "somethingNew":{"day":"alarm","night":"alarm"}}}
        """#
        let decoded = try JSONDecoder().decode(LoopAlertSettings.self, from: Data(json.utf8))
        #expect(decoded.delivery(for: .urgentLow) == LoopAlertDelivery(day: .critical, night: .critical))
        #expect(decoded.delivery(for: .low) == LoopAlertDelivery(day: .critical, night: .silent))
        #expect(decoded.delivery(for: .high) == LoopAlertDelivery(day: .off, night: .off))
        #expect(decoded.delivery(for: .notLooping) == LoopAlertDelivery(day: .silent, night: .silent))
        #expect(decoded.delivery(for: .pumpFailure) == LoopAlertDelivery(day: .sound, night: .sound))
        // A kind the old settings didn't have gets its default.
        #expect(decoded.delivery(for: .fallingFast) == .followerDefault(.fallingFast))
        #expect(decoded.noDataDelivery == LoopAlertDelivery(day: .sound, night: .silent))
        #expect(decoded.usesCritical)

        // Written back as v2 and read again unchanged.
        let again = try JSONDecoder().decode(LoopAlertSettings.self, from: JSONEncoder().encode(decoded))
        #expect(again == decoded)
    }

    @Test func levelFollowsTheNight() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Oslo")!
        let noon = calendar.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 12))!
        let midnight = calendar.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 23, minute: 30))!
        let settings = LoopAlertSettings()
        #expect(settings.level(for: .high, at: noon, calendar: calendar) == .sound)
        #expect(settings.level(for: .high, at: midnight, calendar: calendar) == .silent)
        #expect(settings.level(for: .urgentLow, at: midnight, calendar: calendar) == .critical)
    }

    @Test func noDataLevelsKeepTheOldField() {
        var settings = LoopAlertSettings()
        settings.setNoData(LoopAlertDelivery(day: .sound, night: .silent))
        #expect(settings.noDataSound == .day)
        settings.setNoData(LoopAlertDelivery(day: .silent, night: .silent))
        #expect(settings.noDataSound == .never)
    }

    @Test func fingerprintChangesWithWhatLoopNeeds() {
        var settings = LoopAlertSettings()
        let info = ReturnNotificationInfo(productionEnvironment: true, deviceToken: "a", bundleId: "b", teamId: "c", keyId: "d", apnsKey: "e")
        let base = LoopAlertNightscout.fingerprint(settings: settings, person: "J", info: info)
        #expect(base == LoopAlertNightscout.fingerprint(settings: settings, person: "J", info: info))
        #expect(base != LoopAlertNightscout.fingerprint(settings: settings, person: "K", info: info))
        let newToken = ReturnNotificationInfo(productionEnvironment: true, deviceToken: "z", bundleId: "b", teamId: "c", keyId: "d", apnsKey: "e")
        #expect(base != LoopAlertNightscout.fingerprint(settings: settings, person: "J", info: newToken))
        #expect(base != LoopAlertNightscout.fingerprint(settings: settings, person: "J", info: info, criticalReady: true))
        var levels = settings
        levels.setDelivery(LoopAlertDelivery(day: .critical, night: .silent), for: .fallingFast)
        #expect(base != LoopAlertNightscout.fingerprint(settings: levels, person: "J", info: info))
        settings.night.start = 21 * 60
        #expect(base != LoopAlertNightscout.fingerprint(settings: settings, person: "J", info: info))
    }

    @Test func settingsDecodeWithMissingKeys() throws {
        let decoded = try JSONDecoder().decode(LoopAlertSettings.self, from: Data(#"{"isOn":true,"person":"Julia"}"#.utf8))
        #expect(decoded.isOn)
        #expect(decoded.person == "Julia")
        #expect(decoded.noDataMinutes == 20)
        #expect(decoded.delivery(for: .high) == LoopAlertDelivery(day: .sound, night: .silent))
    }

    @Test func alertDocumentsAreNeverFoods() {
        #expect(LoopAlertNightscout.isAlertDocument(["type": "loopAlertSubscription"]))
        #expect(LoopAlertNightscout.isAlertDocument(["type": "loopAlertState"]))
        #expect(!LoopAlertNightscout.isAlertDocument(["type": "food", "name": "Brød"]))
        #expect(FavoriteFoodSyncDocument.parse(["_id": "a1e75b000000000000000000", "type": "loopAlertSubscription", "person": "Julia"]) == nil)
        #expect(FavoriteFoodSyncDocument.parse(["_id": LoopAlertNightscout.stateID, "type": "loopAlertState", "name": "x", "carbs": 1]) == nil)
        #expect(LoopAlertNightscout.isAlertDocument(["type": "loopSettingsHistory"]))
        #expect(FavoriteFoodSyncDocument.parse(["_id": LoopSettingsHistory.documentID, "type": "loopSettingsHistory", "name": "x", "carbs": 1]) == nil)
    }

    // MARK: Messages

    @Test func ackTreatment() {
        let ack = LoopAlertNightscout.ack(alertID: "low-1795000000", kind: "low", by: "Julia", now: Self.now)
        #expect(ack["eventType"] as? String == "Alert Ack")
        #expect(ack["alertID"] as? String == "low-1795000000")
        #expect(ack["kind"] as? String == "low")
        #expect(ack["by"] as? String == "Julia")
        #expect(ack["enteredBy"] as? String == "LoopFollow")
        #expect(ack["created_at"] as? String == Self.iso(Self.now))
    }

    @Test func settingsTreatmentCarriesClampedRules() throws {
        var low = LoopAlertRule.default(.low)
        low.threshold = 200
        low.repeat = 3
        var urgent = LoopAlertRule.default(.urgentLow)
        urgent.isOn = false
        urgent.quiet = 60
        let message = LoopAlertNightscout.settingsMessage(rules: [urgent.clamped(), low.clamped()], by: "Julia", now: Self.now)
        #expect(message["eventType"] as? String == "Alert Settings")
        let rules = try #require(message["rules"] as? [[String: Any]])
        #expect(rules[0]["kind"] as? String == "urgentLow")
        #expect(rules[0]["isOn"] as? Bool == true)
        #expect(rules[0]["quiet"] as? Int == 15)
        #expect(rules[1]["threshold"] as? Double == 100)
        #expect(rules[1]["repeat"] as? Int == 5)
        var never = LoopAlertRule.default(.high)
        never.repeat = 0
        #expect(never.clamped().repeat == 0)
    }

    // MARK: Falling fast

    @Test func fallingFastDefaultsAndClamping() {
        let rule = LoopAlertRule.default(.fallingFast)
        #expect(rule.isOn && rule.threshold == 180 && rule.rate == 3 && rule.delay == 0 && rule.repeat == 0 && rule.quiet == 60)
        #expect(rule.clamped() == rule)
        var wild = rule
        wild.threshold = 40
        wild.rate = 9
        wild.delay = 30
        wild.repeat = 2
        wild.quiet = 1000
        let clamped = wild.clamped()
        #expect(clamped.threshold == 100)
        #expect(clamped.rate == 4)
        #expect(clamped.delay == 0)
        #expect(clamped.repeat == 5)
        #expect(clamped.quiet == 240)
        wild.threshold = 999
        wild.rate = 0.5
        wild.repeat = 0
        #expect(wild.clamped().threshold == 400)
        #expect(wild.clamped().rate == 1.5)
        #expect(wild.clamped().repeat == 0)
        var noRate = rule
        noRate.rate = nil
        #expect(noRate.clamped().rate == 3)
        // Only falling fast carries a rate.
        #expect(rule.json["rate"] as? Double == 3)
        #expect(LoopAlertRule.default(.low).json["rate"] == nil)
    }

    @Test func rulesDecodeOneByOne() {
        let raw: [Any] = [
            ["kind": "fallingFast", "isOn": true, "threshold": 400, "rate": 2.5, "delay": 0, "repeat": 0, "quiet": 30],
            ["kind": "risingFast", "isOn": true, "threshold": 200],
            "broken",
            ["kind": "low", "isOn": "yes", "threshold": "75", "quiet": NSNull()],
        ]
        let rules = LoopAlertRule.list(raw)
        #expect(rules.map(\.kind) == [.fallingFast, .low])
        #expect(rules[0].rate == 2.5)
        #expect(rules[0].threshold == 400)
        #expect(rules[0].quiet == 30)
        // Odd fields take the defaults, the rule stays.
        #expect(rules[1].isOn == true)
        #expect(rules[1].threshold == 75)
        #expect(rules[1].quiet == LoopAlertRule.default(.low).quiet)
        #expect(LoopAlertRule.list(nil).isEmpty)
    }

    @Test func kindOrder() {
        #expect(LoopAlertKind.allCases == [.urgentLow, .low, .fallingFast, .high, .notLooping, .pumpFailure])
        #expect(LoopAlertKind.severityOrder == [.urgentLow, .pumpFailure, .low, .fallingFast, .notLooping, .high])
        #expect(LoopAlertKind.fallingFast.melody == "loop-falling.caf")
        #expect(LoopAlertKind.pumpFailure.melody == "loop-attention.caf")
        #expect(LoopAlertKind.allCases.allSatisfy { Bundle.main.url(forResource: $0.melody, withExtension: nil) != nil })
    }

    // MARK: Loop's state

    private static func stateDocument(enabled: Bool = true) -> [String: Any] {
        [
            "_id": LoopAlertNightscout.stateID,
            "type": "loopAlertState",
            "version": 1,
            "enabled": enabled,
            "created_at": "2026-01-01T00:00:00.000Z",
            "updatedAt": iso(now),
            "rules": [
                ["kind": "urgentLow", "isOn": true, "threshold": 54, "delay": 0, "repeat": 5, "quiet": 15],
                ["kind": "low", "isOn": true, "threshold": 72, "delay": 10, "repeat": 15, "quiet": 30],
                ["kind": "high", "isOn": false, "threshold": 270, "delay": 30, "repeat": 0, "quiet": 120],
            ],
            "loopPhone": ["person": "Loop-telefonen", "night": ["start": 1320, "end": 420], "delivery": [:]],
            "episodes": [
                ["id": "high-1794990000", "kind": "high", "startedAt": iso(now.addingTimeInterval(-10000)), "endedAt": iso(now.addingTimeInterval(-5000)), "glucose": 260, "pushes": 1],
                ["id": "low-1794999000", "kind": "low", "startedAt": iso(now.addingTimeInterval(-1000)), "endedAt": NSNull(), "glucose": 65, "latestGlucose": 63, "pushes": 2,
                 "lastPushAt": iso(now.addingTimeInterval(-100)), "ackAt": iso(now.addingTimeInterval(-60)), "ackBy": "Julia", "quietUntil": iso(now.addingTimeInterval(1740))],
                ["id": "notLooping-1794999500", "kind": "notLooping", "startedAt": iso(now.addingTimeInterval(-500)), "pushes": 1],
                ["kind": "low"],
            ],
            "subscribers": [
                ["id": "a1e75b000000000000000001", "person": "Julia", "lastPushAt": iso(now.addingTimeInterval(-100)), "lastStatus": 200, "error": NSNull()],
                ["id": "a1e75b000000000000000002", "person": "Far", "error": "decrypt"],
            ],
        ]
    }

    @Test func stateDecodes() throws {
        let state = try #require(LoopAlertState(document: Self.stateDocument()))
        #expect(state.enabled)
        #expect(state.rules.count == 6)
        #expect(state.knownKinds == [.urgentLow, .low, .high])
        #expect(state.rule(.fallingFast) == .default(.fallingFast))
        #expect(state.rule(.low).threshold == 72)
        #expect(state.rule(.low).delay == 10)
        #expect(state.rule(.high).isOn == false)
        #expect(state.rule(.high).repeat == 0)
        // Missing kinds get the defaults.
        #expect(state.rule(.pumpFailure) == .default(.pumpFailure))
        #expect(state.loopPhonePerson == "Loop-telefonen")
        #expect(state.episodes.count == 3) // the one without id is left out
        let low = try #require(state.episodes.first { $0.id == "low-1794999000" })
        #expect(low.isOpen)
        #expect(low.kind == .low)
        #expect(low.latestGlucose == 63)
        #expect(low.ackBy == "Julia")
        #expect(low.quietUntil == Self.now.addingTimeInterval(1740))
        #expect(state.subscribers.count == 2)
        #expect(state.subscribers[0].lastStatus == 200)
        #expect(state.subscribers[0].error == nil)
        #expect(state.subscribers[1].error == "decrypt")
    }

    @Test func openEpisodeIsTheMostSevere() throws {
        let state = try #require(LoopAlertState(document: Self.stateDocument()))
        #expect(state.openEpisode?.id == "low-1794999000")
    }

    @Test func stateIsFoundAmongFoods() {
        let foods: [[String: Any]] = [["_id": "x", "type": "food", "name": "Brød", "carbs": 10], Self.stateDocument(enabled: false)]
        let state = LoopAlertState.find(in: foods)
        #expect(state?.enabled == false)
        #expect(LoopAlertState.find(in: [["_id": "x", "type": "food"]]) == nil)
    }

    @Test func missingEnabledMeansOff() {
        var doc = Self.stateDocument()
        doc.removeValue(forKey: "enabled")
        #expect(LoopAlertState(document: doc)?.enabled == false)
    }

    @Test func episodeTexts() throws {
        let state = try #require(LoopAlertState(document: Self.stateDocument()))
        let low = try #require(state.openEpisode)
        let detail = LoopAlertEpisodeRow.detail(low, now: Self.now)
        #expect(detail.contains("Julia"))
        let notLooping = try #require(state.episodes.first { $0.kind == .notLooping })
        #expect(LoopAlertEpisodeRow.detail(notLooping, now: Self.now) == LoopAlertText.notConfirmed)
        #expect(LoopAlertEpisodeRow.title(notLooping) == LoopAlertKind.notLooping.name)
    }

    // MARK: Push

    @Test func pushFromLoop() {
        let userInfo: [AnyHashable: Any] = [
            "aps": ["alert": ["title": "Lavt: 3,6", "body": "…"], "interruption-level": "time-sensitive"],
            "loopAlert": ["id": "low-1795000000", "kind": "low", "state": "firing", "by": NSNull()],
        ]
        let push = LoopAlertPush(userInfo: userInfo)
        #expect(push?.id == "low-1795000000")
        #expect(push?.state == .firing)
        #expect(push?.by == nil)
        let seen = LoopAlertPush(userInfo: ["loopAlert": ["id": "low-1", "kind": "low", "state": "acknowledged", "by": "Julia"]])
        #expect(seen?.state == .acknowledged)
        #expect(seen?.by == "Julia")
        #expect(push?.level == nil)
        #expect(push?.title == "Lavt: 3,6")
        #expect(push?.melody == nil)
        #expect(push?.isCriticalSound == false)
        #expect(LoopAlertPush(userInfo: ["aps": [:]]) == nil)
        #expect(LoopAlertPush(userInfo: ["loopAlert": ["id": "x", "state": "weird"]]) == nil)
    }

    @Test func criticalPush() throws {
        let userInfo: [AnyHashable: Any] = [
            "aps": ["alert": ["title": "x", "body": "y"], "interruption-level": "critical", "content-available": 1,
                    "sound": ["critical": 1, "name": "loop-urgent-low.caf", "volume": 1.0]],
            "loopAlert": ["id": "urgentLow-1", "kind": "urgentLow", "state": "firing", "level": "critical", "title": "Kritisk lavt: 2,9 mmol/L", "body": "Synker"],
        ]
        let push = try #require(LoopAlertPush(userInfo: userInfo))
        #expect(push.level == .critical)
        #expect(push.melody == "loop-urgent-low.caf")
        #expect(push.isCriticalSound)
        #expect(push.title == "Kritisk lavt: 2,9 mmol/L")
        #expect(push.body == "Synker")
        #expect(push.alertKind == .urgentLow)
        let sound = LoopAlertPush(userInfo: ["aps": ["sound": "loop-high.caf"], "loopAlert": ["id": "h", "kind": "high", "state": "firing", "level": "sound"]])
        #expect(sound?.level == .sound)
        #expect(sound?.melody == "loop-high.caf")
        #expect(sound?.isCriticalSound == false)
        let old = LoopAlertPush(userInfo: ["loopAlert": ["id": "low-1", "kind": "low", "state": "firing", "level": "alarm"]])
        #expect(old?.level == .critical)
        let odd = LoopAlertPush(userInfo: ["loopAlert": ["id": "x", "kind": "low", "state": "firing", "level": "deafening"]])
        #expect(odd != nil && odd?.level == nil)
    }

    // MARK: Confirmations

    @Test func ackQueueKeepsOnePerEpisodeAndDropsOld() throws {
        var queue = LoopAlertAckQueue()
        let tap = LoopAlertPendingAck(alertID: "low-1", kind: "low", by: "Julia", at: Self.now)
        queue.add(tap)
        queue.add(LoopAlertPendingAck(alertID: "low-1", kind: "low", by: "Julia", at: Self.now.addingTimeInterval(30)))
        queue.add(LoopAlertPendingAck(alertID: "high-1", kind: "high", by: "Julia", at: Self.now.addingTimeInterval(60)))
        #expect(queue.items.count == 2)
        #expect(queue.items[0].at == Self.now) // the first tap's time stays
        #expect(queue.contains(alertID: "high-1"))

        // Survives a relaunch.
        let restored = try JSONDecoder().decode(LoopAlertAckQueue.self, from: JSONEncoder().encode(queue))
        #expect(restored == queue)

        queue.prune(now: Self.now.addingTimeInterval(3600))
        #expect(queue.items.count == 2)
        queue.prune(now: Self.now.addingTimeInterval(6 * 3600 + 30))
        #expect(queue.items.map(\.alertID) == ["high-1"])
        queue.remove(alertID: "high-1")
        #expect(queue.isEmpty)

        // The ack carries the tap's time.
        let ack = LoopAlertNightscout.ack(alertID: tap.alertID, kind: tap.kind, by: tap.by, now: tap.at)
        #expect(ack["created_at"] as? String == Self.iso(Self.now))
    }

    @Test func localConfirmationText() throws {
        let state = try #require(LoopAlertState(document: Self.stateDocument()))
        let notLooping = try #require(state.episodes.first { $0.kind == .notLooping })
        let text = LoopAlertEpisodeRow.detail(notLooping, localAck: Self.now, now: Self.now)
        #expect(text == String(format: LoopAlertText.confirmedHere, LoopAlertFormat.time(Self.now)))
        // Loop's own confirmation wins once it is there.
        let low = try #require(state.openEpisode)
        #expect(LoopAlertEpisodeRow.detail(low, localAck: Self.now, now: Self.now).contains("Julia"))
    }

    @Test func summaries() {
        #expect(LoopAlertFormat.deliverySummary(LoopAlertDelivery(day: .off, night: .off)) == LoopAlertText.offOnThisPhone)
        #expect(LoopAlertFormat.deliverySummary(LoopAlertDelivery(day: .critical, night: .critical)) == String(format: LoopAlertText.dayAndNight, LoopAlertText.levelCritical))
        var off = LoopAlertRule.default(.high)
        off.isOn = false
        #expect(LoopAlertFormat.kindSummary(rule: off, delivery: .followerDefault(.high)) == LoopAlertText.offInLoop)
        #expect(LoopAlertFormat.kindSummary(rule: .default(.urgentLow), delivery: LoopAlertDelivery(day: .off, night: .off)) == LoopAlertText.offOnThisPhone)
        let urgent = LoopAlertFormat.kindSummary(rule: .default(.urgentLow), delivery: .followerDefault(.urgentLow))
        #expect(urgent.hasPrefix("< "))
        #expect(urgent.contains(LoopAlertText.levelCritical))
    }

    // MARK: Night window

    @Test func nightWindowAcrossMidnight() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Oslo")!
        func at(_ hour: Int, _ minute: Int = 0) -> Date {
            calendar.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: hour, minute: minute))!
        }
        let night = LoopAlertNight.default
        #expect(night.contains(at(23), calendar: calendar))
        #expect(night.contains(at(3), calendar: calendar))
        #expect(!night.contains(at(7), calendar: calendar))
        #expect(!night.contains(at(12), calendar: calendar))
        #expect(night.contains(at(22), calendar: calendar))
        let day = LoopAlertNight(start: 13 * 60, end: 15 * 60)
        #expect(day.contains(at(14), calendar: calendar))
        #expect(!day.contains(at(16), calendar: calendar))
    }

    // MARK: Old alarms

    @Test func oldAlarmsTurnOffAndBackOn() {
        var low = Alarm(type: .low)
        low.isEnabled = true
        var urgent = Alarm(type: .low)
        urgent.isEnabled = true
        var high = Alarm(type: .high)
        high.isEnabled = false
        var missed = Alarm(type: .missedReading)
        missed.isEnabled = true
        var pump = Alarm(type: .pumpFailure)
        pump.isEnabled = true
        var notLooping = Alarm(type: .notLooping)
        notLooping.isEnabled = true
        var battery = Alarm(type: .battery)
        battery.isEnabled = true

        let all = [low, urgent, high, missed, pump, notLooping, battery]
        let result = LoopAlertTakeover.disable(all)
        #expect(Set(result.turnedOff) == Set([low.id, urgent.id, missed.id, pump.id, notLooping.id]))
        #expect(result.alarms.filter(\.isEnabled).map(\.id) == [battery.id])

        // The high alarm was off before and stays off; a deleted one is just gone.
        let afterDelete = result.alarms.filter { $0.id != pump.id }
        let restored = LoopAlertTakeover.restore(afterDelete, ids: result.turnedOff)
        #expect(Set(restored.filter(\.isEnabled).map(\.id)) == Set([low.id, urgent.id, missed.id, notLooping.id, battery.id]))
        #expect(restored.first { $0.id == high.id }?.isEnabled == false)
    }

    // MARK: Loop's own settings, changed from here (contract: alerts remote v1)

    /// Loop's document with the fields a Loop from 10 December 2026 writes.
    private static func remoteStateDocument(mute: Any = NSNull()) -> [String: Any] {
        var doc = stateDocument()
        doc["remote"] = ["rules", "enabled", "loopPhone", "mute"]
        doc["loopPhone"] = [
            "person": "Walters telefon",
            "night": ["start": 1260, "end": 390],
            "delivery": [
                "urgentLow": ["day": "critical", "night": "silent", "receive": true, "sound": "day"],
                "low": ["day": "sound", "night": "off"],
                // v1 only: read as levels.
                "high": ["receive": true, "sound": "never"],
                // A kind this app doesn't know, and a broken entry: left out, the rest stays.
                "somethingNew": ["day": "sound", "night": "sound"],
                "notLooping": "broken",
            ],
        ] as [String: Any]
        doc["loopPhoneMute"] = mute
        return doc
    }

    @Test func oldStateDocumentHasNoRemoteParts() throws {
        // The document as a Loop before the remote parts writes it: no `remote`, no `loopPhoneMute`.
        let state = try #require(LoopAlertState(document: Self.stateDocument()))
        #expect(state.remote.isEmpty)
        for part in LoopAlertRemotePart.allCases {
            #expect(!state.acceptsRemote(part))
            #expect(!state.acceptsRemote(part.rawValue))
        }
        #expect(state.loopPhoneMute == nil)
        #expect(state.activeMute(at: Self.now) == nil)
        #expect(state.loopPhoneDelivery.isEmpty)
        // The night was already there.
        #expect(state.loopPhoneNight == LoopAlertNight(start: 1320, end: 420))
        // The rest reads as before.
        #expect(state.enabled)
        #expect(state.loopPhonePerson == "Loop-telefonen")
        #expect(state.episodes.count == 3)

        // Without a `loopPhone` at all nothing is known about it.
        var bare = Self.stateDocument()
        bare.removeValue(forKey: "loopPhone")
        let none = try #require(LoopAlertState(document: bare))
        #expect(none.loopPhoneNight == nil)
        #expect(none.loopPhonePerson == nil)
        #expect(none.loopPhoneDelivery.isEmpty)
    }

    @Test func stateReadsRemotePartsAndTheLoopPhone() throws {
        let state = try #require(LoopAlertState(document: Self.remoteStateDocument()))
        #expect(state.remote == ["rules", "enabled", "loopPhone", "mute"])
        #expect(state.acceptsRemote("loopPhone"))
        #expect(state.acceptsRemote("mute"))
        #expect(state.acceptsRemote(.enabled))
        #expect(!state.acceptsRemote("somethingElse"))
        #expect(state.loopPhonePerson == "Walters telefon")
        #expect(state.loopPhoneNight == LoopAlertNight(start: 1260, end: 390))
        #expect(state.loopPhoneDelivery[.urgentLow] == LoopAlertDelivery(day: .critical, night: .silent))
        #expect(state.loopPhoneDelivery[.low] == LoopAlertDelivery(day: .sound, night: .off))
        #expect(state.loopPhoneDelivery[.high] == LoopAlertDelivery(day: .silent, night: .silent))
        #expect(state.loopPhoneDelivery[.notLooping] == nil)
        #expect(state.loopPhoneDelivery.count == 3)
        // A kind the document doesn't list shows Loop's own standard for the Loop phone.
        #expect(state.loopPhoneLevels(.notLooping) == LoopAlertDelivery(day: .off, night: .off))
        #expect(state.loopPhoneLevels(.fallingFast) == LoopAlertDelivery(day: .sound, night: .silent))
        #expect(state.loopPhoneLevels(.low) == LoopAlertDelivery(day: .sound, night: .off))
        // `loopPhoneMute: null`: not muted.
        #expect(state.loopPhoneMute == nil)

        // Only some parts listed: only those are accepted.
        var partial = Self.remoteStateDocument()
        partial["remote"] = ["rules", 7, "mute"] as [Any]
        let some = try #require(LoopAlertState(document: partial))
        #expect(some.remote == ["rules", "mute"])
        #expect(!some.acceptsRemote(.loopPhone))

        // A night outside the day is not a night.
        var odd = Self.remoteStateDocument()
        odd["loopPhone"] = ["person": "X", "night": ["start": 1500, "end": 420]] as [String: Any]
        #expect(try #require(LoopAlertState(document: odd)).loopPhoneNight == nil)
    }

    @Test func muteHoldsUntilItsEnd() throws {
        let since = Self.now.addingTimeInterval(-600)
        let until = Self.now.addingTimeInterval(3000)
        let timed = try #require(LoopAlertState(document: Self.remoteStateDocument(mute: ["since": Self.iso(since), "until": Self.iso(until), "by": "Julia"])))
        let mute = try #require(timed.loopPhoneMute)
        #expect(mute.since == since)
        #expect(mute.until == until)
        #expect(mute.by == "Julia")
        #expect(mute.isActive(at: Self.now))
        #expect(mute.isActive(at: until.addingTimeInterval(-1)))
        // At its end and after, it is over.
        #expect(!mute.isActive(at: until))
        #expect(!mute.isActive(at: until.addingTimeInterval(60)))
        #expect(timed.activeMute(at: Self.now) == mute)
        #expect(timed.activeMute(at: until.addingTimeInterval(60)) == nil)

        // `until: null`, `by: null`: until someone turns them on again.
        let open = try #require(LoopAlertState(document: Self.remoteStateDocument(mute: ["since": Self.iso(since), "until": NSNull(), "by": NSNull()] as [String: Any])))
        let forever = try #require(open.loopPhoneMute)
        #expect(forever.until == nil)
        #expect(forever.by == nil)
        #expect(forever.isActive(at: Self.now.addingTimeInterval(365 * 86400)))

        // Anything but an object is no mute.
        #expect(try #require(LoopAlertState(document: Self.remoteStateDocument(mute: "yes"))).loopPhoneMute == nil)
        #expect(LoopAlertState.Mute(since: nil, until: nil, by: nil).isActive(at: Self.now))
    }

    @Test func memberwiseStateKeepsItsDefaults() {
        let state = LoopAlertState(enabled: true, rules: LoopAlertRule.defaults)
        #expect(state.remote.isEmpty)
        #expect(state.loopPhoneNight == nil)
        #expect(state.loopPhoneDelivery.isEmpty)
        #expect(state.loopPhoneMute == nil)
    }

    /// The message as JSON text with sorted keys, as Nightscout gets it.
    private static func json(_ message: [String: Any]) throws -> String {
        String(decoding: try JSONSerialization.data(withJSONObject: message, options: [.sortedKeys, .withoutEscapingSlashes]), as: UTF8.self)
    }

    @Test func remoteMessagesCarryOnlyWhatChanges() throws {
        let at = Self.iso(Self.now)
        let envelope = #""by":"Julia","created_at":"\#(at)","enteredBy":"LoopFollow""#

        // Loop's master switch (the keys sorted, so `enabled` comes before `enteredBy`).
        #expect(try Self.json(LoopAlertNightscout.settingsMessage(by: "Julia", now: Self.now, enabled: false))
            == #"{"by":"Julia","created_at":"\#(at)","enabled":false,"enteredBy":"LoopFollow","eventType":"Alert Settings"}"#)
        #expect(LoopAlertNightscout.settingsMessage(by: "Julia", now: Self.now, enabled: true)["enabled"] as? Bool == true)

        // The Loop phone's night window, alone.
        #expect(try Self.json(LoopAlertNightscout.settingsMessage(by: "Julia", now: Self.now, loopPhoneNight: LoopAlertNight(start: 1260, end: 390)))
            == #"{\#(envelope),"eventType":"Alert Settings","loopPhone":{"night":{"end":390,"start":1260}}}"#)

        // One kind's levels, alone: day and night, and none of the v1 fields.
        #expect(try Self.json(LoopAlertNightscout.settingsMessage(by: "Julia", now: Self.now, loopPhoneDelivery: [.high: LoopAlertDelivery(day: .sound, night: .off)]))
            == #"{\#(envelope),"eventType":"Alert Settings","loopPhone":{"delivery":{"high":{"day":"sound","night":"off"}}}}"#)

        // Mute until a time, until turned on again, and unmute.
        let until = Self.now.addingTimeInterval(3600)
        #expect(try Self.json(LoopAlertNightscout.settingsMessage(by: "Julia", now: Self.now, mute: .on(until: until)))
            == #"{\#(envelope),"eventType":"Alert Settings","loopPhoneMute":{"on":true,"until":"\#(Self.iso(until))"}}"#)
        #expect(try Self.json(LoopAlertNightscout.settingsMessage(by: "Julia", now: Self.now, mute: .on(until: nil)))
            == #"{\#(envelope),"eventType":"Alert Settings","loopPhoneMute":{"on":true}}"#)
        #expect(try Self.json(LoopAlertNightscout.settingsMessage(by: "Julia", now: Self.now, mute: .off))
            == #"{\#(envelope),"eventType":"Alert Settings","loopPhoneMute":{"on":false}}"#)

        // Nothing asked for: the envelope only, no empty `loopPhone`, no `rules`.
        let empty = LoopAlertNightscout.settingsMessage(by: "Julia", now: Self.now)
        #expect(Set(empty.keys) == ["eventType", "created_at", "enteredBy", "by"])

        // Everything at once keeps each key.
        let all = LoopAlertNightscout.settingsMessage(by: "Julia", now: Self.now, enabled: true, loopPhoneNight: .default,
                                                      loopPhoneDelivery: [.low: LoopAlertDelivery(day: .critical, night: .critical), .high: LoopAlertDelivery(day: .off, night: .off)], mute: .off)
        #expect(Set(all.keys) == ["eventType", "created_at", "enteredBy", "by", "enabled", "loopPhone", "loopPhoneMute"])
        let phone = try #require(all["loopPhone"] as? [String: Any])
        #expect(Set(phone.keys) == ["night", "delivery"])
        #expect(Set((phone["delivery"] as? [String: Any] ?? [:]).keys) == ["low", "high"])

        // The rules message is as before.
        let rules = LoopAlertNightscout.settingsMessage(rules: [.default(.low)], by: "Julia", now: Self.now)
        #expect(Set(rules.keys) == ["eventType", "created_at", "enteredBy", "by", "rules"])
    }

    @Test func muteUntilFiveIsOfferedUntilQuarterToFive() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Oslo"))
        func at(_ hour: Int, _ minute: Int) -> Date {
            calendar.date(from: DateComponents(year: 2026, month: 12, day: 10, hour: hour, minute: minute))!
        }
        #expect(LoopAlertMuteRequest.fivePM(now: at(8, 30), calendar: calendar) == at(17, 0))
        #expect(LoopAlertMuteRequest.fivePM(now: at(16, 45), calendar: calendar) == at(17, 0))
        #expect(LoopAlertMuteRequest.fivePM(now: at(16, 46), calendar: calendar) == nil)
        #expect(LoopAlertMuteRequest.fivePM(now: at(17, 0), calendar: calendar) == nil)
        #expect(LoopAlertMuteRequest.fivePM(now: at(21, 0), calendar: calendar) == nil)
    }

    @Test func sentChangesShowUntilLoopHasThem() throws {
        let document = Self.remoteStateDocument()
        let state = try #require(LoopAlertState(document: document)) // updatedAt == now
        let sentAt = Self.now.addingTimeInterval(30)
        let until = sentAt.addingTimeInterval(3600)
        var overlay = LoopAlertRemoteOverlay()
        #expect(overlay.isEmpty)
        overlay.enabled = .init(value: false, at: sentAt)
        overlay.night = .init(value: LoopAlertNight(start: 1200, end: 360), at: sentAt)
        overlay.delivery[.low] = .init(value: LoopAlertDelivery(day: .silent, night: .silent), at: sentAt)
        overlay.mute = .init(value: .on(until: until), at: sentAt)
        #expect(!overlay.isEmpty)

        // Shown at once, over what Loop says.
        let soon = sentAt.addingTimeInterval(5)
        let shown = overlay.applied(to: state, person: "Julia", now: soon)
        #expect(shown.enabled == false)
        #expect(shown.loopPhoneNight == LoopAlertNight(start: 1200, end: 360))
        #expect(shown.loopPhoneDelivery[.low] == LoopAlertDelivery(day: .silent, night: .silent))
        #expect(shown.loopPhoneDelivery[.urgentLow] == LoopAlertDelivery(day: .critical, night: .silent))
        #expect(shown.activeMute(at: soon) == LoopAlertState.Mute(since: sentAt, until: until, by: "Julia"))
        #expect(overlay.isWaiting(now: soon))
        // Loop's own state is untouched.
        #expect(state.enabled)

        // A document from before the send confirms nothing, whatever it says.
        var same = overlay
        same.prune(confirmedBy: state, now: soon)
        #expect(same == overlay)

        // A newer document that still has the old values: keep showing what was sent.
        var newer = document
        newer["updatedAt"] = Self.iso(sentAt.addingTimeInterval(60))
        var waiting = overlay
        waiting.prune(confirmedBy: LoopAlertState(document: newer), now: sentAt.addingTimeInterval(70))
        #expect(waiting == overlay)

        // A newer document with some of it: those are let go, the rest stays.
        newer["enabled"] = false
        newer["loopPhoneMute"] = ["since": Self.iso(sentAt), "until": Self.iso(until), "by": "Julia"]
        var partly = overlay
        partly.prune(confirmedBy: LoopAlertState(document: newer), now: sentAt.addingTimeInterval(70))
        #expect(partly.enabled == nil)
        #expect(partly.mute == nil)
        #expect(partly.night != nil)
        #expect(partly.delivery[.low] != nil)

        // With all of it, nothing is left.
        newer["loopPhone"] = ["person": "Walters telefon", "night": ["start": 1200, "end": 360], "delivery": ["low": ["day": "silent", "night": "silent"]]] as [String: Any]
        partly.prune(confirmedBy: LoopAlertState(document: newer), now: sentAt.addingTimeInterval(70))
        #expect(partly.isEmpty)

        // After 10 minutes without an answer: what Loop says is shown, and the overlay lets go.
        let late = sentAt.addingTimeInterval(LoopAlertRemoteOverlay.lifetime + 1)
        #expect(overlay.applied(to: state, person: "Julia", now: late) == state)
        #expect(!overlay.isWaiting(now: late))
        var expired = overlay
        expired.prune(confirmedBy: state, now: late)
        #expect(expired.isEmpty)
        // Just before, it still holds.
        #expect(overlay.isWaiting(now: sentAt.addingTimeInterval(LoopAlertRemoteOverlay.lifetime - 1)))
    }

    @Test func sentMuteMatchesWhatLoopShows() {
        let until = Self.now.addingTimeInterval(3600)
        let timed = LoopAlertState.Mute(since: Self.now, until: until.addingTimeInterval(0.4), by: "Julia")
        let open = LoopAlertState.Mute(since: Self.now, until: nil, by: nil)
        #expect(LoopAlertRemoteOverlay.matches(.on(until: until), timed, now: Self.now))
        #expect(!LoopAlertRemoteOverlay.matches(.on(until: until.addingTimeInterval(1800)), timed, now: Self.now))
        #expect(!LoopAlertRemoteOverlay.matches(.on(until: nil), timed, now: Self.now))
        #expect(LoopAlertRemoteOverlay.matches(.on(until: nil), open, now: Self.now))
        #expect(!LoopAlertRemoteOverlay.matches(.on(until: until), open, now: Self.now))
        #expect(!LoopAlertRemoteOverlay.matches(.on(until: until), nil, now: Self.now))
        // Unmuted: no mute, or one that is over.
        #expect(LoopAlertRemoteOverlay.matches(.off, nil, now: Self.now))
        #expect(LoopAlertRemoteOverlay.matches(.off, timed, now: until.addingTimeInterval(60)))
        #expect(!LoopAlertRemoteOverlay.matches(.off, timed, now: Self.now))

        // An unmute sent here hides a mute Loop still shows.
        var overlay = LoopAlertRemoteOverlay()
        overlay.mute = .init(value: .off, at: Self.now)
        let muted = LoopAlertState(enabled: true, rules: LoopAlertRule.defaults, loopPhoneMute: open)
        #expect(overlay.applied(to: muted, person: "Julia", now: Self.now.addingTimeInterval(5)).loopPhoneMute == nil)
    }

    @Test func loopPhoneNameAndSummaries() {
        let named = LoopAlertState(enabled: true, rules: LoopAlertRule.defaults, loopPhonePerson: "  Walters telefon ")
        #expect(LoopAlertFormat.loopPhoneName(named) == "Walters telefon")
        let unnamed = LoopAlertState(enabled: true, rules: LoopAlertRule.defaults, loopPhonePerson: " ")
        #expect(LoopAlertFormat.loopPhoneName(unnamed) == LoopAlertText.loopPhoneFallback)
        #expect(LoopAlertFormat.loopPhoneName(nil) == LoopAlertText.loopPhoneFallback)
        #expect(LoopAlertFormat.capitalized("the Loop phone") == "The Loop phone")
        #expect(LoopAlertFormat.capitalized("") == "")
        // Off on the Loop phone is not «off on this phone».
        let off = LoopAlertDelivery(day: .off, night: .off)
        #expect(LoopAlertFormat.deliverySummary(off, off: LoopAlertText.levelOff) == LoopAlertText.levelOff)
        #expect(LoopAlertFormat.deliverySummary(off) == LoopAlertText.offOnThisPhone)
        // The mute in words carries the phone's name.
        let open = LoopAlertFormat.muteStatus(LoopAlertState.Mute(since: nil, until: nil, by: nil), name: "Walters telefon")
        #expect(open == String(format: LoopAlertText.loopPhoneMutedUntilTurnedOn, "Walters telefon"))
        let timed = LoopAlertFormat.muteStatus(LoopAlertState.Mute(since: nil, until: Self.now, by: nil), name: "Walters telefon")
        #expect(timed.contains("Walters telefon"))
        #expect(timed != open)
    }

    /// 10 December 2026: Julia turned alerts off in Loop from the status section, and the Loop
    /// phone's section still said «alerts come as usual». Off goes before the mute and before
    /// «as usual»: then no phone gets anything.
    @Test("#off in Loop is never «as usual» on the Loop phone")
    func offInLoopIsNeverAsUsualOnTheLoopPhone() {
        let mute = LoopAlertState.Mute(since: nil, until: nil, by: "Julia")
        if case .asUsual = LoopAlertState(enabled: true, rules: []).loopPhoneAlerts(at: Self.now) {} else {
            Issue.record("on and not muted is «as usual»")
        }
        if case .muted = LoopAlertState(enabled: true, rules: [], loopPhoneMute: mute).loopPhoneAlerts(at: Self.now) {} else {
            Issue.record("on and muted is «muted»")
        }
        if case .off = LoopAlertState(enabled: false, rules: []).loopPhoneAlerts(at: Self.now) {} else {
            Issue.record("off in Loop must not read as «as usual»")
        }
        if case .off = LoopAlertState(enabled: false, rules: [], loopPhoneMute: mute).loopPhoneAlerts(at: Self.now) {} else {
            Issue.record("off in Loop goes before the mute")
        }
    }

    // MARK: The expired pod and its beeping (contract: pod quiet v1)

    private static let podExpiredAt = now.addingTimeInterval(-2 * 3600)
    private static let podStopsAt = now.addingTimeInterval(6 * 3600)

    /// A pod two hours past its 72, as Loop's state has it.
    private static func pod(beeping: Bool = true, quietAt: Date? = nil, quietBy: String? = nil, failedAt: Date? = nil) -> LoopAlertState.Pod {
        LoopAlertState.Pod(expiredAt: podExpiredAt, stopsAt: podStopsAt, beeping: beeping, quietAt: quietAt, quietBy: quietBy, failedAt: failedAt)
    }

    /// The banner for `pod` in a document written at `updatedAt`, on a phone that can ask.
    private static func banner(_ pod: LoopAlertState.Pod?, askedAt: Date? = nil, updatedAt: Date? = now, canAsk: Bool = true, at date: Date = now) -> LoopPodBanner? {
        LoopPodBanner.make(pod: pod, askedAt: askedAt, updatedAt: updatedAt, canAsk: canAsk, now: date)
    }

    @Test func podIsReadFromTheStateDocument() throws {
        // A Loop from before the pod part: no `pod`, and `pod` not in `remote`.
        let old = try #require(LoopAlertState(document: Self.remoteStateDocument()))
        #expect(old.pod == nil)
        #expect(!old.acceptsRemote(.pod))
        #expect(LoopAlertState(enabled: true, rules: LoopAlertRule.defaults).pod == nil)

        // Everything there.
        let quietAt = Self.now.addingTimeInterval(-600.25)
        let failedAt = Self.now.addingTimeInterval(-900)
        var doc = Self.remoteStateDocument()
        doc["remote"] = ["rules", "enabled", "loopPhone", "mute", "pod"]
        doc["pod"] = [
            "expiredAt": Self.iso(Self.podExpiredAt), "stopsAt": Self.iso(Self.podStopsAt), "beeping": true,
            "quietAt": Self.iso(quietAt), "quietBy": "Julia", "failedAt": Self.iso(failedAt),
        ] as [String: Any]
        let full = try #require(LoopAlertState(document: doc))
        #expect(full.acceptsRemote(.pod))
        #expect(full.acceptsRemote("pod"))
        #expect(full.pod == LoopAlertState.Pod(expiredAt: Self.podExpiredAt, stopsAt: Self.podStopsAt, beeping: true, quietAt: quietAt, quietBy: "Julia", failedAt: failedAt))
        #expect(full.pod?.lastHourStartsAt == Self.podStopsAt.addingTimeInterval(-3600))
        // The rest of the document reads as before.
        #expect(full.loopPhonePerson == "Walters telefon")
        #expect(full.episodes.count == 3)

        // As Loop writes it while the pod beeps: the others null.
        doc["pod"] = [
            "expiredAt": Self.iso(Self.podExpiredAt), "stopsAt": Self.iso(Self.podStopsAt), "beeping": true,
            "quietAt": NSNull(), "quietBy": NSNull(), "failedAt": NSNull(),
        ] as [String: Any]
        #expect(try #require(LoopAlertState(document: doc)).pod == LoopAlertState.Pod(expiredAt: Self.podExpiredAt, stopsAt: Self.podStopsAt, beeping: true))

        // Missing keys: nil and not beeping. Only `stopsAt` is needed.
        doc["pod"] = ["stopsAt": Self.iso(Self.podStopsAt), "quietBy": ""]
        let bareState = try #require(LoopAlertState(document: doc))
        let bare = try #require(bareState.pod)
        #expect(bare == LoopAlertState.Pod(expiredAt: nil, stopsAt: Self.podStopsAt, beeping: false, quietAt: nil, quietBy: nil, failedAt: nil))

        // Without `stopsAt` (or with one that is no date) the whole object is left out; the document stays.
        doc["pod"] = ["expiredAt": Self.iso(Self.podExpiredAt), "beeping": true] as [String: Any]
        #expect(try #require(LoopAlertState(document: doc)).pod == nil)
        doc["pod"] = ["stopsAt": "soon", "beeping": true] as [String: Any]
        #expect(try #require(LoopAlertState(document: doc)).pod == nil)

        // null, or anything but an object: no expired pod.
        doc["pod"] = NSNull()
        #expect(try #require(LoopAlertState(document: doc)).pod == nil)
        doc["pod"] = "expired"
        #expect(try #require(LoopAlertState(document: doc)).pod == nil)
    }

    @Test func podQuietMessageCarriesOnlyThat() throws {
        let at = Self.iso(Self.now)
        let message = LoopAlertNightscout.settingsMessage(by: "Julia", now: Self.now, podQuiet: true)
        #expect(try Self.json(message)
            == #"{"by":"Julia","created_at":"\#(at)","enteredBy":"LoopFollow","eventType":"Alert Settings","podQuiet":true}"#)
        #expect(Set(message.keys) == ["eventType", "created_at", "enteredBy", "by", "podQuiet"])
        #expect(message["podQuiet"] as? Bool == true)
        // Never sent as false: without it the key is not there.
        #expect(LoopAlertNightscout.settingsMessage(by: "Julia", now: Self.now, mute: .off)["podQuiet"] == nil)
        #expect(LoopAlertNightscout.settingsMessage(rules: [.default(.low)], by: "Julia", now: Self.now)["podQuiet"] == nil)
    }

    @Test func podBannerWhileThePodBeeps() throws {
        let banner = try #require(Self.banner(Self.pod()))
        #expect(banner.phase == .beeping)
        #expect(banner.stopsAt == Self.podStopsAt)
        #expect(!banner.isLastHour)
        #expect(banner.showsButton)
        #expect(!banner.isWaiting)
        #expect(!banner.isQuiet)
        #expect(banner.title == LoopAlertText.podExpiredBeepingTitle)
        #expect(banner.deadline == String(format: LoopAlertText.podDeliversUntil, LoopAlertFormat.time(Self.podStopsAt)))
        // The button says the rest.
        #expect(banner.status == nil)

        // No expired pod: no banner.
        #expect(Self.banner(nil) == nil)
        #expect(Self.banner(nil, askedAt: Self.now) == nil)
    }

    @Test func podBannerHasNoButtonWhenThisPhoneCannotAsk() throws {
        // Loop too old to take it: `pod` not in `remote`.
        var doc = Self.remoteStateDocument()
        doc["pod"] = ["stopsAt": Self.iso(Self.podStopsAt), "beeping": true] as [String: Any]
        let oldLoop = try #require(LoopAlertState(document: doc))
        #expect(oldLoop.pod != nil)
        #expect(!LoopPodBanner.canAsk(state: oldLoop, canWrite: true))
        // Loop takes it, but the Nightscout token can't write.
        doc["remote"] = ["rules", "pod"]
        let newLoop = try #require(LoopAlertState(document: doc))
        #expect(!LoopPodBanner.canAsk(state: newLoop, canWrite: false))
        #expect(LoopPodBanner.canAsk(state: newLoop, canWrite: true))
        #expect(!LoopPodBanner.canAsk(state: nil, canWrite: true))

        // The banner is there all the same, and says where it is done instead.
        let banner = try #require(Self.banner(oldLoop.pod, canAsk: LoopPodBanner.canAsk(state: oldLoop, canWrite: true)))
        #expect(banner.phase == .beeping)
        #expect(!banner.showsButton)
        #expect(banner.title == LoopAlertText.podExpiredBeepingTitle)
        #expect(banner.status == LoopAlertText.podStopInLoop)
        // A failed try from another phone: what happened, and where it is done.
        let failed = try #require(Self.banner(Self.pod(failedAt: Self.now.addingTimeInterval(-60)), canAsk: false))
        #expect(!failed.showsButton)
        #expect(failed.status?.hasSuffix(LoopAlertText.podStopInLoop) == true)
    }

    @Test func podAskWaitsForANewerDocument() throws {
        // The document is from `now`; the button is tapped 30 seconds later.
        let askedAt = Self.now.addingTimeInterval(30)
        let soon = askedAt.addingTimeInterval(10)
        let waiting = try #require(Self.banner(Self.pod(), askedAt: askedAt, at: soon))
        #expect(waiting.phase == .asked)
        #expect(waiting.showsButton)
        #expect(waiting.isWaiting)
        #expect(waiting.title == LoopAlertText.podExpiredBeepingTitle)
        #expect(waiting.status == LoopAlertText.podAsked)

        // A document from before the send confirms nothing, whatever it says.
        let quietAt = askedAt.addingTimeInterval(-5)
        let older = Self.pod(beeping: false, quietAt: quietAt, quietBy: "Lasse")
        #expect(Self.banner(older, askedAt: askedAt, updatedAt: askedAt.addingTimeInterval(-1), at: soon)?.phase == .asked)
        #expect(Self.banner(older, askedAt: askedAt, updatedAt: nil, at: soon)?.phase == .asked)
        #expect(LoopPodBanner.pendingAsk(pod: older, askedAt: askedAt, updatedAt: askedAt.addingTimeInterval(-1)) == askedAt)

        // A newer document where the pod still beeps and nothing was tried: Loop hasn't taken it yet.
        let later = askedAt.addingTimeInterval(120)
        #expect(Self.banner(Self.pod(), askedAt: askedAt, updatedAt: askedAt.addingTimeInterval(60), at: later)?.phase == .asked)

        // A newer document that shows it stopped: confirmed, with who and when, and when it starts again.
        let stoppedAt = askedAt.addingTimeInterval(200)
        let stopped = Self.pod(beeping: false, quietAt: stoppedAt, quietBy: "Julia")
        let done = try #require(Self.banner(stopped, askedAt: askedAt, updatedAt: stoppedAt.addingTimeInterval(2), at: stoppedAt.addingTimeInterval(20)))
        #expect(done.phase == .quiet(at: stoppedAt, by: "Julia"))
        #expect(!done.showsButton)
        #expect(!done.isWaiting)
        #expect(done.isQuiet)
        #expect(done.title == LoopAlertText.podExpiredTitle)
        #expect(done.status == String(format: LoopAlertText.podQuietBy, "Julia", LoopAlertFormat.time(stoppedAt))
            + " " + String(format: LoopAlertText.podBeepsAgainAt, LoopAlertFormat.time(Self.podStopsAt.addingTimeInterval(-3600))))
        #expect(LoopPodBanner.pendingAsk(pod: stopped, askedAt: askedAt, updatedAt: stoppedAt.addingTimeInterval(2)) == nil)

        // The same without an ask from here (stopped from another phone, or in Loop itself).
        #expect(Self.banner(stopped, updatedAt: stoppedAt.addingTimeInterval(2), at: stoppedAt.addingTimeInterval(20)) == done)
        #expect(LoopPodBanner.stopped(at: stoppedAt, by: "Loop") == String(format: LoopAlertText.podQuietInLoop, LoopAlertFormat.time(stoppedAt)))
        #expect(LoopPodBanner.stopped(at: stoppedAt, by: nil) == String(format: LoopAlertText.podQuietAt, LoopAlertFormat.time(stoppedAt)))
        #expect(LoopPodBanner.stopped(at: stoppedAt, by: " ") == String(format: LoopAlertText.podQuietAt, LoopAlertFormat.time(stoppedAt)))
        #expect(LoopPodBanner.stopped(at: nil, by: "Julia") == LoopAlertText.podQuiet)

        // An ask from before this pod expired was about an earlier pod.
        let earlier = Self.podExpiredAt.addingTimeInterval(-3600)
        #expect(Self.banner(Self.pod(), askedAt: earlier, updatedAt: earlier.addingTimeInterval(-60))?.phase == .beeping)
    }

    @Test func podAskThatDidNotReachThePod() throws {
        let askedAt = Self.now.addingTimeInterval(30)
        let failedAt = askedAt.addingTimeInterval(200)
        let failed = try #require(Self.banner(Self.pod(failedAt: failedAt), askedAt: askedAt, updatedAt: failedAt.addingTimeInterval(2), at: failedAt.addingTimeInterval(20)))
        #expect(failed.phase == .failed(at: failedAt))
        // The button is back, to try again.
        #expect(failed.showsButton)
        #expect(!failed.isWaiting)
        #expect(failed.title == LoopAlertText.podExpiredBeepingTitle)
        #expect(failed.status == String(format: LoopAlertText.podFailed, LoopAlertFormat.time(failedAt)))

        // Tried again: the old failure doesn't answer the new ask, also in a newer document.
        let again = failedAt.addingTimeInterval(60)
        #expect(Self.banner(Self.pod(failedAt: failedAt), askedAt: again, updatedAt: failedAt.addingTimeInterval(2), at: again.addingTimeInterval(5))?.phase == .asked)
        #expect(Self.banner(Self.pod(failedAt: failedAt), askedAt: again, updatedAt: again.addingTimeInterval(30), at: again.addingTimeInterval(40))?.phase == .asked)
        // The same failure in a document older than the ask doesn't answer it either.
        #expect(Self.banner(Self.pod(failedAt: failedAt), askedAt: askedAt, updatedAt: askedAt.addingTimeInterval(-1), at: askedAt.addingTimeInterval(5))?.phase == .asked)

        // A failed try nobody asked for from here (another phone's) shows too.
        #expect(Self.banner(Self.pod(failedAt: Self.now.addingTimeInterval(-300)))?.phase == .failed(at: Self.now.addingTimeInterval(-300)))
        // A stop after the failure settled it: when the pod beeps again that is a new alert, not a failure.
        let settled = Self.pod(quietAt: Self.now.addingTimeInterval(-200), quietBy: "Julia", failedAt: Self.now.addingTimeInterval(-300))
        #expect(Self.banner(settled)?.phase == .beeping)
    }

    @Test func podAskIsGivenUpAfterFifteenMinutes() throws {
        let askedAt = Self.now.addingTimeInterval(30)
        let before = askedAt.addingTimeInterval(LoopPodBanner.answerTimeout - 1)
        let after = askedAt.addingTimeInterval(LoopPodBanner.answerTimeout)
        #expect(LoopPodBanner.answerTimeout == 15 * 60)
        #expect(Self.banner(Self.pod(), askedAt: askedAt, at: before)?.phase == .asked)
        let gaveUp = try #require(Self.banner(Self.pod(), askedAt: askedAt, at: after))
        #expect(gaveUp.phase == .noAnswer)
        #expect(gaveUp.showsButton)
        #expect(!gaveUp.isWaiting)
        #expect(gaveUp.status == LoopAlertText.podNoAnswer)
        // Also when Loop has written its document since, without a word about the pod.
        #expect(Self.banner(Self.pod(), askedAt: askedAt, updatedAt: askedAt.addingTimeInterval(600), at: after)?.phase == .noAnswer)
        // Loop answers late: that is what is shown.
        let late = after.addingTimeInterval(300)
        #expect(Self.banner(Self.pod(beeping: false, quietAt: late, quietBy: "Julia"), askedAt: askedAt, updatedAt: late.addingTimeInterval(1), at: late.addingTimeInterval(10))?.phase == .quiet(at: late, by: "Julia"))
        // Given up on, and the document on hand says the pod is quiet: no «try again» for a quiet pod.
        #expect(Self.banner(Self.pod(beeping: false), askedAt: askedAt, updatedAt: askedAt.addingTimeInterval(-1), at: after)?.phase == .quiet(at: nil, by: nil))
    }

    @Test func podBannerClaimsNoStopLoopHasNotReported() throws {
        // Quiet, but Loop has not said anyone stopped the beeping (the pod may not have begun):
        // the card says the pod is expired and how long it delivers, nothing about a stop.
        let early = try #require(Self.banner(Self.pod(beeping: false)))
        #expect(early.phase == .quiet(at: nil, by: nil))
        #expect(early.status == nil)
        #expect(!early.showsButton)
        // In the last hour it still says what happens when the pod stops.
        let late = try #require(Self.banner(Self.pod(beeping: false), at: Self.podStopsAt.addingTimeInterval(-600)))
        #expect(late.status == String(format: LoopAlertText.podBeepsWhenStopped, LoopAlertFormat.time(Self.podStopsAt)))
    }

    @Test func podBannerInTheLastHourAndAfter() throws {
        let lastHour = Self.podStopsAt.addingTimeInterval(-3600)
        #expect(Self.banner(Self.pod(), at: lastHour.addingTimeInterval(-1))?.isLastHour == false)

        // The last hour: the pod has started a new alert and beeps again.
        let stoppedAt = Self.now.addingTimeInterval(300)
        let beepingAgain = Self.pod(quietAt: stoppedAt, quietBy: "Julia")
        let banner = try #require(Self.banner(beepingAgain, askedAt: Self.now.addingTimeInterval(30), updatedAt: lastHour.addingTimeInterval(5), at: lastHour.addingTimeInterval(10)))
        // The earlier ask was answered by the stop; this beeping is new.
        #expect(banner.phase == .beeping)
        #expect(banner.isLastHour)
        #expect(banner.showsButton)
        #expect(banner.title == String(format: LoopAlertText.podStopsAtTitle, LoopAlertFormat.time(Self.podStopsAt)))
        #expect(banner.deadline == LoopAlertText.podNoInsulinAfter)
        #expect(Self.banner(Self.pod(), at: lastHour)?.isLastHour == true)

        // Stopped in the last hour: it says what happens when the pod stops.
        let quietAt = lastHour.addingTimeInterval(600)
        let quiet = try #require(Self.banner(Self.pod(beeping: false, quietAt: quietAt, quietBy: "Loop"), updatedAt: quietAt, at: quietAt.addingTimeInterval(30)))
        #expect(quiet.phase == .quiet(at: quietAt, by: "Loop"))
        #expect(quiet.isLastHour)
        #expect(quiet.isQuiet)
        #expect(quiet.title == String(format: LoopAlertText.podStopsAtTitle, LoopAlertFormat.time(Self.podStopsAt)))
        #expect(quiet.status == String(format: LoopAlertText.podQuietInLoop, LoopAlertFormat.time(quietAt))
            + " " + String(format: LoopAlertText.podBeepsWhenStopped, LoopAlertFormat.time(Self.podStopsAt)))

        // Until the pod stops; from then on the pod tile says it, and the banner is gone.
        #expect(Self.banner(Self.pod(), at: Self.podStopsAt.addingTimeInterval(-1)) != nil)
        #expect(Self.banner(Self.pod(), at: Self.podStopsAt) == nil)
        #expect(Self.banner(Self.pod(beeping: false), at: Self.podStopsAt.addingTimeInterval(3600)) == nil)
        #expect(Self.banner(Self.pod(), askedAt: Self.podStopsAt.addingTimeInterval(-60), at: Self.podStopsAt.addingTimeInterval(1)) == nil)
    }
}
