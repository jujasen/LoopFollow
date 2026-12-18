// LoopFollow
// EveningWatchTests.swift

import Foundation
@testable import LoopFollow
import Testing

/// Loop's evening watch as LoopFollow reads it from Nightscout. The documents are the ones Loop's
/// `EveningWatchTreatment` writes.
struct EveningWatchTests {
    private static let now = Date(timeIntervalSince1970: 1_793_000_000)

    private static func iso(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }

    private static func suggestion(id: String = "e1", made: Date = now.addingTimeInterval(-25 * 60)) -> [String: AnyObject] {
        [
            "_id": "ns-\(id)",
            "eventType": "AI Bolus Suggestion",
            "source": "eveningWatch",
            "trigger": "rising",
            "created_at": iso(made), "timestamp": iso(made),
            "expiresAt": iso(made.addingTimeInterval(3 * 3600)),
            "suggestionID": id,
            "units": 0.25,
            "reason": "9,3 og opp 1,1 siste halvtime. 0,26 E om bord.",
            "glucose": 9.3,
            "mealName": "🌙 Kveldsvakt",
            "enteredBy": "Loop",
        ] as [String: Any] as [String: AnyObject]
    }

    private static func doseNote(id: String = "a1", at date: Date = now.addingTimeInterval(-10 * 60), state: String = "given") -> [String: AnyObject] {
        [
            "eventType": "Note",
            "source": "eveningWatch",
            "actionID": id,
            "created_at": iso(date), "timestamp": iso(date),
            "units": 0.2,
            "glucose": 10.0,
            "state": state,
            "enteredBy": "Loop",
            "notes": "🌙 Kveldsvakten ga 0,2 E: 10,0 og opp 0,9 siste halvtime.",
        ] as [String: Any] as [String: AnyObject]
    }

    private static func log(at date: Date) -> [String: AnyObject] {
        [
            "eventType": "Evening Watch Log",
            "source": "eveningWatch",
            "created_at": iso(date), "timestamp": iso(date),
            "mode": "automatic",
            "learnedUnits": 0.45,
            "actions": [
                ["id": "a1", "kind": "automatic", "trigger": "rising", "date": iso(date.addingTimeInterval(6900)), "glucose": 9.1, "units": 0.25, "state": "given", "givenUnits": 0.25, "iob": 0.26],
            ],
            "entries": [
                ["date": iso(date.addingTimeInterval(300)), "kind": "belowLimit", "glucose": 7.6],
                ["date": iso(date.addingTimeInterval(6900)), "kind": "dosed", "glucose": 9.1, "value": 0.25],
                ["date": iso(date.addingTimeInterval(7200)), "kind": "recentBolus", "glucose": 9.3, "until": iso(date.addingTimeInterval(10500))],
            ],
        ] as [String: Any] as [String: AnyObject]
    }

    @Test("#tonight — Home shows the doses all evening while Loop's watch doses by itself")
    func tonight() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Oslo")!
        func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
            calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
        }
        func dose(_ id: String, _ date: Date, _ units: Double, state: String = "given") -> EveningWatch.Log.Action {
            EveningWatch.Log.Action(id: id, kind: "automatic", trigger: "high", date: date, glucose: 13.1, units: units, state: state, givenUnits: state == "given" ? units : nil, iob: 0.9, change30: 0.1, givenFrom: "watch")
        }
        var settings = EveningWatch.LoopSettings()
        settings.mode = .automatic
        settings.allDay = true
        settings.start = 20 * 60
        settings.end = 2 * 60
        let log = EveningWatch.Log(date: at(8, 6), mode: "automatic", learnedUnits: 0.34, actions: [
            dose("day", at(8, 17, 21), 0.35),
            dose("a", at(8, 21, 16), 0.15),
            dose("b", at(8, 23, 59), 0.25),
            dose("c", at(9, 0, 46), 0.15),
            dose("failed", at(9, 0, 50), 0.15, state: "failed"),
        ], entries: [])

        // Past midnight, an hour and more after the last dose: still there, with the evening's doses only.
        let late = try #require(EveningWatch.tonight(settings: settings, log: log, now: at(9, 1, 50), calendar: calendar))
        #expect(late.doses.map(\.id) == ["a", "b", "c", "failed"])
        #expect(abs(late.units - 0.55) < 0.001)
        #expect(late.until == at(9, 2))

        // Early in the evening, before any dose: the banner is there and says so.
        let early = try #require(EveningWatch.tonight(settings: settings, log: log, now: at(8, 20, 30), calendar: calendar))
        #expect(early.doses.isEmpty)
        #expect(early.units == 0)
        #expect(early.until == at(9, 2))

        // Outside the window, and when it only suggests: no banner.
        #expect(EveningWatch.tonight(settings: settings, log: log, now: at(9, 2, 5), calendar: calendar) == nil)
        #expect(EveningWatch.tonight(settings: settings, log: log, now: at(8, 15), calendar: calendar) == nil)
        settings.mode = .suggest
        #expect(EveningWatch.tonight(settings: settings, log: log, now: at(8, 22), calendar: calendar) == nil)
        #expect(EveningWatch.tonight(settings: nil, log: log, now: at(8, 22), calendar: calendar) == nil)
    }

    @Test("#suggestion — the evening watch's is read as one and stays for hours")
    func suggestion() throws {
        let suggestion = try #require(AIBolusSuggestion(treatment: Self.suggestion(), now: Self.now))
        #expect(suggestion.isEveningWatch)
        #expect(suggestion.nsID == "ns-e1")
        #expect(suggestion.expiresAt > Self.now.addingTimeInterval(2 * 3600))
        #expect(AIBolusSuggestionText.title(suggestion).contains(EveningWatchText.symbol))
        #expect(AIBolusSuggestionText.lapses(suggestion) == EveningWatchText.staysHint)
    }

    @Test("#alarm — sounds for an open evening watch suggestion, not for the meal watch's")
    func alarm() {
        let store = AIBolusSuggestionStore(defaults: UserDefaults(suiteName: "EveningWatchTests.alarm")!)
        var meal = Self.suggestion(id: "m1")
        meal.removeValue(forKey: "source")
        store.update(AIBolusSuggestion.parse([meal], now: Self.now), now: Self.now)
        #expect(store.openEveningWatch(now: Self.now) == nil)

        store.update(AIBolusSuggestion.parse([meal, Self.suggestion()], now: Self.now), now: Self.now)
        let open = store.openEveningWatch(now: Self.now)
        #expect(open?.id == "e1")
        #expect(open?.units == 0.25)

        var data = AlarmData.withBattery(nil)
        data.eveningWatch = open
        #expect(EveningWatchCondition().evaluate(alarm: Alarm(type: .eveningWatch), data: data, now: Self.now))
        data.eveningWatch = nil
        #expect(!EveningWatchCondition().evaluate(alarm: Alarm(type: .eveningWatch), data: data, now: Self.now))
    }

    @Test("#hide — a suggestion hidden here is no longer open for the alarm")
    func hidden() throws {
        // Start clean: an earlier run on the same simulator has already hidden the suggestion.
        let defaults = UserDefaults(suiteName: "EveningWatchTests.hidden")!
        defaults.removePersistentDomain(forName: "EveningWatchTests.hidden")
        let store = AIBolusSuggestionStore(defaults: defaults)
        store.update(AIBolusSuggestion.parse([Self.suggestion()], now: Self.now), now: Self.now)
        let suggestion = try #require(store.visible(now: Self.now).first)
        store.hide(suggestion, at: Self.now)
        #expect(store.openEveningWatch(now: Self.now) == nil)
    }

    @Test("#log — reads tonight's log and takes the newest")
    func log() throws {
        let older = Self.log(at: Self.now.addingTimeInterval(-86400))
        let newest = Self.log(at: Self.now.addingTimeInterval(-3 * 3600))
        let log = try #require(EveningWatch.latestLog(in: [older, newest, Self.doseNote()]))
        #expect(abs(log.date.timeIntervalSince(Self.now.addingTimeInterval(-3 * 3600))) < 1)
        #expect(log.mode == "automatic")
        #expect(log.learnedUnits == 0.45)
        #expect(log.actions.count == 1)
        #expect(log.actions[0].isAutomatic)
        #expect(log.actions[0].givenUnits == 0.25)
        #expect(log.entries.map(\.kind) == ["belowLimit", "dosed", "recentBolus"])
        #expect(log.entries[2].until != nil)
    }

    @Test("#doses — each automatic dose is announced once, and only recent ones")
    func doses() {
        let notes = [Self.doseNote(id: "a1"), Self.doseNote(id: "a2", state: "failed"), Self.doseNote(id: "old", at: Self.now.addingTimeInterval(-3 * 3600))]
        let fresh = EveningWatch.newDoseNotes(in: notes, announced: [], now: Self.now)
        #expect(fresh.map(\.actionID) == ["a1", "a2"])
        #expect(fresh[0].given)
        #expect(!fresh[1].given)
        #expect(EveningWatch.newDoseNotes(in: notes, announced: ["a1", "a2"], now: Self.now).isEmpty)

        var other = Self.doseNote()
        other.removeValue(forKey: "source")
        #expect(EveningWatch.newDoseNotes(in: [other], announced: [], now: Self.now).isEmpty)
    }

    @Test("#settings — Loop's settings from the profile")
    func settings() throws {
        let json = #"{"mode":"automatic","start":1230,"end":60,"lateFrom":1380,"risingFromMmol":9,"highFromMmol":11,"startUnits":0.5,"maximumIOB":1,"maximumPerEvening":1.2,"dosesPerEvening":3,"minutesBetween":75,"maximumUnits":0.8,"learnedUnits":0.45}"#
        let settings = try JSONDecoder().decode(EveningWatch.LoopSettings.self, from: Data(json.utf8))
        #expect(settings.mode == .automatic)
        #expect(EveningWatchText.clock(settings.start ?? 0) == "20:30")
        #expect(settings.learnedUnits == 0.45)
        #expect(settings.allDay == nil, "a Loop build before around the clock does not send it")

        let aroundTheClock = try JSONDecoder().decode(EveningWatch.LoopSettings.self, from: Data(#"{"mode":"suggest","allDay":true,"start":1110,"end":60}"#.utf8))
        #expect(aroundTheClock.allDay == true)
    }

    @Test("#rename — an alarm still called Kveldsvakt becomes the high watch; a name of one's own stays")
    func rename() {
        var former = Alarm(type: .eveningWatch)
        former.name = "Kveldsvakt"
        var own = Alarm(type: .eveningWatch)
        own.name = "Walter kveld"
        var other = Alarm(type: .low)
        other.name = "Kveldsvakt"

        let renamed = EveningWatch.renamingFormerName(in: [former, own, other])
        #expect(renamed?.map(\.name) == [EveningWatchText.name, "Walter kveld", "Kveldsvakt"])
        #expect(EveningWatch.renamingFormerName(in: renamed ?? []) == nil, "nothing left to rename")
        #expect(!EveningWatchText.formerNames.contains(EveningWatchText.name))
    }

    // MARK: Changing Loop's settings from here

    private static let profileSettings = #"{"mode":"suggest","allDay":false,"start":1140,"end":60,"lateFrom":1380,"risingFromMmol":9,"highFromMmol":11,"startUnits":0.5,"maximumIOB":1.6,"maximumPerEvening":1.5,"dosesPerEvening":4,"minutesBetween":45,"maximumUnits":0.8,"learnedUnits":0.45,"followsAI":true,"remote":2}"#

    private static func loopSettings(_ json: String = profileSettings) throws -> EveningWatch.LoopSettings {
        try JSONDecoder().decode(EveningWatch.LoopSettings.self, from: Data(json.utf8))
    }

    @Test("#remote — only a Loop that says so takes changes from LoopFollow")
    func remoteFlag() throws {
        let new = try Self.loopSettings()
        #expect(new.remote == 2)
        #expect(new.canChangeFromHere)
        // A profile from an older Loop has no `remote` and still decodes.
        let old = try Self.loopSettings(#"{"mode":"automatic","start":1230,"end":60,"followsAI":true}"#)
        #expect(old.remote == nil)
        #expect(!old.canChangeFromHere)
        #expect(old.mode == .automatic)
        #expect(try !Self.loopSettings(#"{"mode":"off","remote":1}"#).canChangeFromHere)
        #expect(try Self.loopSettings(#"{"mode":"off","remote":3}"#).canChangeFromHere)
        // Stored and read back, the flag is kept.
        let stored = try JSONDecoder().decode(EveningWatch.LoopSettings.self, from: JSONEncoder().encode(new))
        #expect(stored == new)
        #expect(EveningWatch.LoopSettings().remote == nil)
    }

    @Test("#remote — the draft starts from Loop's settings; what the profile lacks takes Loop's default")
    func remoteDraftFromSettings() throws {
        let draft = EveningWatch.RemoteDraft(try Self.loopSettings())
        #expect(draft.mode == .suggest)
        #expect(draft.followsAI)
        #expect(!draft.allDay)
        #expect(draft.start == 1140 && draft.end == 60 && draft.lateFrom == 1380)
        #expect(draft.risingFrom == 9 && draft.highFrom == 11)
        #expect(draft.startUnits == 0.5 && draft.maximumIOB == 1.6 && draft.maximumPerEvening == 1.5)
        #expect(draft.dosesPerEvening == 4 && draft.minutesBetween == 45)
        // Loop's defaults, as in its `EveningWatchSettings`.
        #expect(EveningWatch.RemoteDraft(EveningWatch.LoopSettings()) == EveningWatch.RemoteDraft())
        #expect(EveningWatch.RemoteDraft().pairs.map(\.key) == ["mode", "followsAI", "allDay", "start", "end", "lateFrom", "risingFrom", "highFrom", "startUnits", "maximumIOB", "maximumPerEvening", "dosesPerEvening", "minutesBetween"])
        #expect(EveningWatch.RemoteDraft().pairs.map(\.value) == ["off", "on", "off", "1140", "60", "1380", "9.0", "11.0", "0.5", "1.6", "1.5", "4", "45"])
    }

    @Test("#remote — the message has only the changed keys, with a point as decimal sign")
    func remoteText() throws {
        let base = EveningWatch.RemoteDraft(try Self.loopSettings())
        #expect(base.text(changedFrom: base) == nil, "nothing changed, nothing to send")
        #expect(!base.hasChanges(from: base))

        var draft = base
        draft.risingFrom = 9.5
        #expect(draft.text(changedFrom: base) == "risingFrom:9.5")

        draft.mode = .automatic
        draft.followsAI = false
        draft.allDay = true
        draft.start = 1200
        draft.end = 120
        draft.lateFrom = 1350
        draft.highFrom = 12
        draft.startUnits = 0.35
        draft.maximumIOB = 1.2
        draft.maximumPerEvening = 1.05
        draft.dosesPerEvening = 3
        draft.minutesBetween = 60
        #expect(draft.text(changedFrom: base) == "mode:automatic,followsAI:off,allDay:on,start:1200,end:120,lateFrom:1350,risingFrom:9.5,highFrom:12.0,startUnits:0.35,maximumIOB:1.2,maximumPerEvening:1.05,dosesPerEvening:3,minutesBetween:60")

        // Back on: «on».
        var on = base
        on.followsAI = false
        var back = on
        back.followsAI = true
        back.mode = .off
        #expect(back.text(changedFrom: on) == "mode:off,followsAI:on")

        // A stepper's rounding noise is not a change, and never goes out as 0.15000000000000002.
        var noisy = base
        noisy.startUnits = 0.35 + 0.05 + 0.05 + 0.05 // 0.49999999999999994
        #expect(noisy.startUnits != base.startUnits)
        #expect(noisy.text(changedFrom: base) == nil)
        noisy.startUnits = 0.1 + 0.05
        #expect(noisy.text(changedFrom: base) == "startUnits:0.15")

        #expect(EveningWatch.remoteResetLearnedText == "resetLearned:on")
        #expect(EveningWatch.remoteAction == "watch")
    }

    @Test("#remote — numbers never follow the phone's language, and no value can break the message")
    func remoteNumbers() {
        #expect(EveningWatch.RemoteDraft.number(9.5) == "9.5")
        #expect(EveningWatch.RemoteDraft.number(9) == "9.0")
        #expect(EveningWatch.RemoteDraft.number(0.35) == "0.35")
        #expect(EveningWatch.RemoteDraft.number(0.3) == "0.3")
        #expect(EveningWatch.RemoteDraft.number(1.05) == "1.05")
        #expect(EveningWatch.RemoteDraft.number(13) == "13.0")
        #expect(EveningWatch.RemoteDraft.number(0.1 + 0.2) == "0.3")
        for value in [0.1, 0.35, 2.0, 9.5, 16.0] {
            let text = EveningWatch.RemoteDraft.number(value)
            #expect(!text.contains(",") && !text.contains(":"))
            #expect(Double(text) == value)
        }
        // A value with a separator in it is left out with its key.
        #expect(EveningWatch.remoteText([("mode", "off"), ("bad", "1,5"), ("worse", "a:b"), ("empty", ""), ("start", "60")]) == "mode:off,start:60")
    }

    @Test("#remote — what was sent shows until the profile has it, for at most 10 minutes")
    func remotePending() throws {
        let profile = try Self.loopSettings()
        var draft = EveningWatch.RemoteDraft(profile)
        draft.mode = .automatic
        draft.risingFrom = 9.5
        let sentAt = Self.now
        let pending = EveningWatch.RemotePending(draft: draft, sentAt: sentAt)

        // The old profile doesn't confirm it; the sent values are shown over it.
        #expect(!pending.isConfirmed(by: profile))
        #expect(!pending.isConfirmed(by: nil))
        let shown = try #require(pending.shown(over: profile, now: sentAt.addingTimeInterval(60)))
        #expect(shown.mode == .automatic)
        #expect(shown.risingFromMmol == 9.5)
        // What the draft doesn't hold stays as Loop has it.
        #expect(shown.learnedUnits == 0.45)
        #expect(shown.maximumUnits == 0.8)
        #expect(shown.remote == 2)
        #expect(EveningWatch.RemoteDraft(shown) == draft)

        // After 10 minutes what Loop says is shown again.
        #expect(pending.holds(now: sentAt.addingTimeInterval(599)))
        #expect(!pending.holds(now: sentAt.addingTimeInterval(601)))
        #expect(pending.shown(over: profile, now: sentAt.addingTimeInterval(601)) == profile)
        #expect(pending.shown(over: nil, now: sentAt) == nil)

        // Loop's new profile has it.
        let updated = try Self.loopSettings(Self.profileSettings.replacingOccurrences(of: #""mode":"suggest""#, with: #""mode":"automatic""#).replacingOccurrences(of: #""risingFromMmol":9,"#, with: #""risingFromMmol":9.5,"#))
        #expect(pending.isConfirmed(by: updated))

        // The learned dose reset: gone at once, confirmed when the profile has none.
        let reset = EveningWatch.RemotePending(draft: nil, resetLearned: true, sentAt: sentAt)
        #expect(reset.shown(over: profile, now: sentAt)?.learnedUnits == nil)
        #expect(reset.shown(over: profile, now: sentAt)?.mode == .suggest)
        #expect(!reset.isConfirmed(by: profile))
        #expect(reset.isConfirmed(by: try Self.loopSettings(Self.profileSettings.replacingOccurrences(of: #""learnedUnits":0.45,"#, with: ""))))
    }

    @Test("#remote — when Loop's settings change under the draft, only what the user touched stays")
    func remoteRebase() throws {
        let old = EveningWatch.RemoteDraft(try Self.loopSettings())
        var draft = old
        draft.highFrom = 12.5
        draft.minutesBetween = 60
        var new = old
        new.mode = .automatic
        new.highFrom = 10
        new.start = 1200
        let rebased = draft.rebased(from: old, to: new)
        #expect(rebased.mode == .automatic)
        #expect(rebased.start == 1200)
        #expect(rebased.highFrom == 12.5)
        #expect(rebased.minutesBetween == 60)
        #expect(rebased.text(changedFrom: new) == "highFrom:12.5,minutesBetween:60")
        // Nothing touched: the draft is simply Loop's.
        #expect(old.rebased(from: old, to: new) == new)
    }

    @Test("#remote — saving Automatic says when it gives by itself and how much")
    func remoteAutomaticWording() throws {
        var draft = EveningWatch.RemoteDraft(try Self.loopSettings())
        draft.start = 1200
        draft.end = 120
        draft.maximumPerEvening = 1.2
        let evening = EveningWatchText.confirmAutomatic(draft)
        #expect(evening.contains("20:00") && evening.contains("02:00"))
        #expect(evening.contains(EveningWatchText.unitsWithUnit(1.2)))
        draft.allDay = true
        #expect(EveningWatchText.confirmAutomatic(draft) != evening)
        #expect(EveningWatchText.modeFooter(draft) == EveningWatchText.modeSuggestFooter)
        draft.mode = .automatic
        #expect(EveningWatchText.modeFooter(draft) == EveningWatchText.modeAutomaticAllDayFooter)
    }
}
