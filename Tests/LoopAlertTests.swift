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
        settings.setDelivery(LoopAlertDelivery(receive: false, sound: .never), for: .high)
        let doc = LoopAlertNightscout.subscription(settings: settings, person: "Julia", push: "BLOB", now: Self.now)
        #expect(doc["_id"] as? String == LoopAlertNightscout.subscriptionID(installID: "install-1"))
        #expect(doc["type"] as? String == "loopAlertSubscription")
        #expect(doc["version"] as? Int == 1)
        #expect(doc["person"] as? String == "Julia")
        #expect(doc["created_at"] as? String == "2026-01-01T00:00:00.000Z")
        #expect(doc["updatedAt"] as? String == Self.iso(Self.now))
        #expect(doc["push"] as? String == "BLOB")
        #expect(doc["name"] == nil && doc["carbs"] == nil)
        let night = try #require(doc["night"] as? [String: Int])
        #expect(night == ["start": 1320, "end": 420])
        let delivery = try #require(doc["delivery"] as? [String: [String: Any]])
        #expect(Set(delivery.keys) == ["urgentLow", "low", "high", "notLooping", "pumpFailure"])
        #expect(delivery["high"]?["receive"] as? Bool == false)
        #expect(delivery["high"]?["sound"] as? String == "never")
        #expect(delivery["urgentLow"]?["sound"] as? String == "always")
        // Valid JSON for Nightscout.
        _ = try JSONSerialization.data(withJSONObject: doc)
    }

    @Test func followerDefaults() {
        let settings = LoopAlertSettings()
        #expect(settings.delivery(for: .urgentLow) == LoopAlertDelivery(receive: true, sound: .always))
        #expect(settings.delivery(for: .low).sound == .always)
        #expect(settings.delivery(for: .high).sound == .day)
        #expect(settings.delivery(for: .notLooping).sound == .always)
        #expect(settings.delivery(for: .pumpFailure).sound == .always)
        #expect(settings.isOn == false)
    }

    @Test func fingerprintChangesWithWhatLoopNeeds() {
        var settings = LoopAlertSettings()
        let info = ReturnNotificationInfo(productionEnvironment: true, deviceToken: "a", bundleId: "b", teamId: "c", keyId: "d", apnsKey: "e")
        let base = LoopAlertNightscout.fingerprint(settings: settings, person: "J", info: info)
        #expect(base == LoopAlertNightscout.fingerprint(settings: settings, person: "J", info: info))
        #expect(base != LoopAlertNightscout.fingerprint(settings: settings, person: "K", info: info))
        let newToken = ReturnNotificationInfo(productionEnvironment: true, deviceToken: "z", bundleId: "b", teamId: "c", keyId: "d", apnsKey: "e")
        #expect(base != LoopAlertNightscout.fingerprint(settings: settings, person: "J", info: newToken))
        settings.night.start = 21 * 60
        #expect(base != LoopAlertNightscout.fingerprint(settings: settings, person: "J", info: info))
    }

    @Test func settingsDecodeWithMissingKeys() throws {
        let decoded = try JSONDecoder().decode(LoopAlertSettings.self, from: Data(#"{"isOn":true,"person":"Julia"}"#.utf8))
        #expect(decoded.isOn)
        #expect(decoded.person == "Julia")
        #expect(decoded.noDataMinutes == 20)
        #expect(decoded.delivery(for: .high).sound == .day)
    }

    @Test func alertDocumentsAreNeverFoods() {
        #expect(LoopAlertNightscout.isAlertDocument(["type": "loopAlertSubscription"]))
        #expect(LoopAlertNightscout.isAlertDocument(["type": "loopAlertState"]))
        #expect(!LoopAlertNightscout.isAlertDocument(["type": "food", "name": "Brød"]))
        #expect(FavoriteFoodSyncDocument.parse(["_id": "a1e75b000000000000000000", "type": "loopAlertSubscription", "person": "Julia"]) == nil)
        #expect(FavoriteFoodSyncDocument.parse(["_id": LoopAlertNightscout.stateID, "type": "loopAlertState", "name": "x", "carbs": 1]) == nil)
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
        #expect(state.rules.count == 5)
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
        #expect(LoopAlertPush(userInfo: ["aps": [:]]) == nil)
        #expect(LoopAlertPush(userInfo: ["loopAlert": ["id": "x", "state": "weird"]]) == nil)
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
}
