// LoopFollow
// LoopAlertText.swift

import Foundation

/// The texts of Loop's alerts here (table LoopAlerts).
enum LoopAlertText {
    static var missingNightscout: String { String(localized: "Nightscout is not set up.", table: "LoopAlerts", comment: "Loop alerts: no Nightscout") }
    static var missingSecret: String { String(localized: "Scan Loop's QR code under Remote control first. Loop's alerts use it to keep this phone's push address secret.", table: "LoopAlerts", comment: "Loop alerts: the QR secret is missing") }
    static var missingDeviceToken: String { String(localized: "This phone has no push address yet. Open LoopFollow again in a moment. If it stays like this, turn on notifications for LoopFollow in the iOS settings.", table: "LoopAlerts", comment: "Loop alerts: no APNs device token") }
    static var missingAPNs: String { String(localized: "LoopFollow's APNs key is missing. Add it under Settings → APN.", table: "LoopAlerts", comment: "Loop alerts: LoopFollow's APNs key id or key is missing") }
    static var tokenCannotWriteFood: String { String(localized: "The Nightscout token can't write to the food collection. It needs a role with api:food:create, update and delete (the role loopfollow has it).", table: "LoopAlerts", comment: "Loop alerts: the subscription was refused") }
    static var tokenCannotWrite: String { String(localized: "The Nightscout token can't write treatments, so Loop isn't told.", table: "LoopAlerts", comment: "Loop alerts: a treatment was refused") }
    static var nightscoutAnswered: String { String(localized: "Nightscout answered %d.", table: "LoopAlerts", comment: "Loop alerts: HTTP status (1: status)") }
    static var rulesSent: String { String(localized: "Sent. Loop uses the new rules after its next run, within 5 minutes.", table: "LoopAlerts", comment: "Loop alerts: the rules were sent") }
    static var noDataTitle: String { String(localized: "No new readings for %d min", table: "LoopAlerts", comment: "Notification title (1: minutes)") }
    static var noDataBody: String { String(localized: "LoopFollow hasn't seen a new reading since %@. Check Walter's phone and Nightscout.", table: "LoopAlerts", comment: "Notification body (1: time of the last reading)") }
    static var kindUrgentLow: String { String(localized: "Urgent low", table: "LoopAlerts", comment: "Alert kind") }
    static var kindLow: String { String(localized: "Low", table: "LoopAlerts", comment: "Alert kind") }
    static var kindHigh: String { String(localized: "High", table: "LoopAlerts", comment: "Alert kind") }
    static var kindNotLooping: String { String(localized: "Loop not running", table: "LoopAlerts", comment: "Alert kind") }
    static var kindPumpFailure: String { String(localized: "Possible pump failure", table: "LoopAlerts", comment: "Alert kind") }
    static var kindFallingFast: String { String(localized: "Falling fast", table: "LoopAlerts", comment: "Alert kind") }
    static var levelCritical: String { String(localized: "Critical", table: "LoopAlerts", comment: "Delivery level: a critical alert") }
    static var levelSound: String { String(localized: "Sound", table: "LoopAlerts", comment: "Delivery level") }
    static var levelSilent: String { String(localized: "Silent", table: "LoopAlerts", comment: "Delivery level") }
    static var levelOff: String { String(localized: "Off", table: "LoopAlerts", comment: "Delivery level") }
    static var levelCriticalInfo: String { String(localized: "Notification with the melody that gets through silent mode and Focus, like Dexcom. Needs Apple to have approved critical alerts for the app.", table: "LoopAlerts", comment: "Delivery level description: critical") }
    static var levelSoundInfo: String { String(localized: "Notification with the melody. Silent when the phone is on silent.", table: "LoopAlerts", comment: "Delivery level description: sound") }
    static var levelSilentInfo: String { String(localized: "Notification without sound.", table: "LoopAlerts", comment: "Delivery level description: silent") }
    static var levelOffInfo: String { String(localized: "No notification on this phone.", table: "LoopAlerts", comment: "Delivery level description: off") }
    static var dayWindow: String { String(localized: "Day (%@)", table: "LoopAlerts", comment: "Section: level by day (1: time span, e.g. 07:00–22:00)") }
    static var nightWindow: String { String(localized: "Night (%@)", table: "LoopAlerts", comment: "Section: level by night (1: time span)") }
    static var onThisPhone: String { String(localized: "On this phone", table: "LoopAlerts", comment: "Header above the day and night levels") }
    static var onThisPhoneFooter: String { String(localized: "Only this phone. The others choose for themselves.", table: "LoopAlerts", comment: "Footer under the day and night levels") }
    static var ruleForEveryone: String { String(localized: "Rule for everyone", table: "LoopAlerts", comment: "Section: the shared rule of one kind") }
    static var ruleForEveryoneFooter: String { String(localized: "The rule decides when Loop alerts, for everyone who follows. It is sent to Loop when you save.", table: "LoopAlerts", comment: "Footer under the shared rule") }
    static var offOnThisPhone: String { String(localized: "Off on this phone", table: "LoopAlerts", comment: "Kind summary: this phone gets nothing") }
    static var offInLoop: String { String(localized: "Off in Loop", table: "LoopAlerts", comment: "Kind summary: the shared rule is off") }
    static var dayAndNight: String { String(localized: "%@ day and night", table: "LoopAlerts", comment: "Kind summary: same level by day and night (1: level)") }
    static var dayThenNight: String { String(localized: "%1$@ by day, %2$@ at night", table: "LoopAlerts", comment: "Kind summary (1: level by day, 2: level at night)") }
    static var alertsSection: String { String(localized: "Alerts", table: "LoopAlerts", comment: "Section with one row per kind") }
    static var alertsSectionFooter: String { String(localized: "Tap an alert to choose what this phone gets by day and at night, and to change the rule for everyone.", table: "LoopAlerts", comment: "Footer under the list of kinds") }
    static var nightFooter: String { String(localized: "Day and night above follow this window, on this phone.", table: "LoopAlerts", comment: "Footer under the night window") }
    static var fallingBy: String { String(localized: "Falling %@", table: "LoopAlerts", comment: "Falling fast summary (1: rate per minute)") }
    static var atAnyLevel: String { String(localized: "At Any Level", table: "LoopAlerts", comment: "Falling fast: no glucose limit") }
    static var belowLower: String { String(localized: "below %@", table: "LoopAlerts", comment: "Falling fast summary: glucose limit (1: glucose)") }
    static var fallsBy: String { String(localized: "Falls by", table: "LoopAlerts", comment: "Falling fast: rate picker") }
    static var onlyBelow: String { String(localized: "Only below", table: "LoopAlerts", comment: "Falling fast: glucose limit") }
    static var perMinute: String { String(localized: "%@/min", table: "LoopAlerts", comment: "A rate per minute (1: glucose with unit)") }
    static var fallingFastFooter: String { String(localized: "Loop alerts when glucose has fallen this fast over the last 15 minutes. It stays quiet while a low alert is open.", table: "LoopAlerts", comment: "Falling fast rule footer") }
    static var loopNeedsUpdate: String { String(localized: "This Loop doesn't know this alert yet. Update Loop to use it.", table: "LoopAlerts", comment: "A kind Loop's document has no rule for") }
    static var criticalSection: String { String(localized: "Critical Alerts", table: "LoopAlerts", comment: "Section about critical alerts") }
    static var criticalOn: String { String(localized: "Critical alerts are on", table: "LoopAlerts", comment: "Critical alerts enabled") }
    static var criticalNotSupported: String { String(localized: "Apple hasn't approved critical alerts for LoopFollow yet. Until then Critical is an ordinary notification with the melody, which doesn't get through silent mode.", table: "LoopAlerts", comment: "Critical alerts not supported (no entitlement)") }
    static var criticalOff: String { String(localized: "Critical alerts are turned off", table: "LoopAlerts", comment: "Critical alerts disabled by the user") }
    static var openSettings: String { String(localized: "Open Settings", table: "LoopAlerts", comment: "Button opening iOS settings") }
    static var noDataLevelsFooter: String { String(localized: "LoopFollow checks this itself, because Loop can't alert when Walter's phone is off or without network. It comes as a notification, with or without sound.", table: "LoopAlerts", comment: "No-data section footer") }
    static var confirm: String { String(localized: "Confirm", table: "LoopAlerts", comment: "Button on the Home card: confirm the alert") }
    static var confirmedHere: String { String(localized: "You confirmed %@. Loop is told at its next run.", table: "LoopAlerts", comment: "Card: confirmed on this phone, not yet in Loop's state (1: time)") }
    static var pendingAcks: String { String(localized: "Confirmations not sent yet: %d. LoopFollow keeps trying.", table: "LoopAlerts", comment: "Status (1: count)") }
    static var title: String { String(localized: "Alerts from Loop", table: "LoopAlerts", comment: "Screen title") }
    static var useAlerts: String { String(localized: "Use alerts from Loop", table: "LoopAlerts", comment: "Master switch") }
    static var useAlertsFooter: String { String(localized: "Loop on Walter's phone decides when to alert and sends a push here. Tap the alert to confirm that you have seen it. Then it stops repeating for the others too.", table: "LoopAlerts", comment: "Under the master switch") }
    static var yourName: String { String(localized: "Your name", table: "LoopAlerts", comment: "Field label") }
    static var yourNameFooter: String { String(localized: "The others see «%@ has seen it» when you confirm.", table: "LoopAlerts", comment: "Under the name (1: the name)") }
    static var night: String { String(localized: "Night", table: "LoopAlerts", comment: "Section") }
    static var nightFrom: String { String(localized: "Night from", table: "LoopAlerts", comment: "Time picker") }
    static var nightTo: String { String(localized: "Night to", table: "LoopAlerts", comment: "Time picker") }
    static var noDataSection: String { String(localized: "No new readings", table: "LoopAlerts", comment: "Section") }
    static var noDataToggle: String { String(localized: "Alert when no new readings come", table: "LoopAlerts", comment: "Toggle") }
    static var after: String { String(localized: "After", table: "LoopAlerts", comment: "Stepper label") }
    static var on: String { String(localized: "On", table: "LoopAlerts", comment: "Toggle") }
    static var below: String { String(localized: "Below", table: "LoopAlerts", comment: "Threshold label") }
    static var above: String { String(localized: "Above", table: "LoopAlerts", comment: "Threshold label") }
    static var lastsAtLeast: String { String(localized: "Lasts at least", table: "LoopAlerts", comment: "Delay label") }
    static var repeatLabel: String { String(localized: "Repeat until confirmed", table: "LoopAlerts", comment: "Repeat label") }
    static var never: String { String(localized: "Never", table: "LoopAlerts", comment: "Repeat: never") }
    static var quietLabel: String { String(localized: "Quiet after confirmed", table: "LoopAlerts", comment: "Quiet label") }
    static var rulesFooter: String { String(localized: "Urgent low can't be turned off and is quiet for at most 15 minutes. An alert comes again at once if it gets worse.", table: "LoopAlerts", comment: "Section footer") }
    static var rulesUnknown: String { String(localized: "The rules show up when Loop has put its alerts in Nightscout.", table: "LoopAlerts", comment: "Rules section without Loop's document") }
    static var saveInLoop: String { String(localized: "Save in Loop", table: "LoopAlerts", comment: "Button") }
    static var status: String { String(localized: "Status", table: "LoopAlerts", comment: "Section") }
    static var loopHasNoAlerts: String { String(localized: "Loop has no alerts in Nightscout yet. It needs a newer Loop build.", table: "LoopAlerts", comment: "Status") }
    static var alertsOffInLoop: String { String(localized: "All alerts from Loop are turned off", table: "LoopAlerts", comment: "Status") }
    static var alertsOffInLoopHint: String { String(localized: "Your old alarms stay as they are until alerts are turned on in Loop (Loop → Settings → Alerts).", table: "LoopAlerts", comment: "Status hint") }
    static var alertsOnInLoop: String { String(localized: "Alerts from Loop are on", table: "LoopAlerts", comment: "Status") }
    static var subscribed: String { String(localized: "Signed up with Loop %@", table: "LoopAlerts", comment: "Status (1: time)") }
    static var sending: String { String(localized: "Sending …", table: "LoopAlerts", comment: "Status") }
    static var lastPush: String { String(localized: "Loop's last push here: %@ (answer %d)", table: "LoopAlerts", comment: "Status (1: time, 2: APNs status)") }
    static var noPushYet: String { String(localized: "Loop hasn't sent anything here yet.", table: "LoopAlerts", comment: "Status") }
    static var notListed: String { String(localized: "Loop doesn't list this phone yet. It reads sign-ups every 10 minutes.", table: "LoopAlerts", comment: "Status") }
    static var pushError: String { String(localized: "Loop couldn't reach this phone: %@", table: "LoopAlerts", comment: "Status (1: error)") }
    static var oldAlarmsOff: String { String(localized: "Old alarms turned off here: %d", table: "LoopAlerts", comment: "Status (1: count)") }
    static var oldAlarmsOffFooter: String { String(localized: "They are turned on again when you turn off alerts from Loop.", table: "LoopAlerts", comment: "Status footer") }
    static var notConfirmed: String { String(localized: "Not confirmed yet", table: "LoopAlerts", comment: "Card") }
    static var seenBy: String { String(localized: "%@ has seen it %@", table: "LoopAlerts", comment: "Card (1: name, 2: time)") }
    static var quietUntil: String { String(localized: "Quiet until %@", table: "LoopAlerts", comment: "Card (1: time)") }
    static var minutes: String { String(localized: "%d min", table: "LoopAlerts", comment: "Duration") }
    static var oldAlarmsLink: String { String(localized: "Old alarms", table: "LoopAlerts", comment: "Section header in the alarm list") }
    static var readError: String { String(localized: "Couldn't read Nightscout: %@", table: "LoopAlerts", comment: "Status (1: error)") }

    // Loop's own settings, changed from here (contract: alerts remote v1).
    static var remoteSent: String { String(localized: "Sent. Loop uses it after its next run, within 5 minutes.", table: "LoopAlerts", comment: "Loop alerts: a change to Loop's own settings was sent") }
    static var loopPhoneFallback: String { String(localized: "the Loop phone", table: "LoopAlerts", comment: "Loop alerts: the phone Loop runs on, when Loop gives no name for it; used inside sentences and as a header") }
    static var loopPhoneNeedsUpdate: String { String(localized: "Update Loop to change its phone's alerts from here.", table: "LoopAlerts", comment: "Loop alerts: this Loop doesn't take changes to the Loop phone's alerts from LoopFollow") }
    static var loopPhoneAlertsOff: String { String(localized: "No alerts on %@: all alerts from Loop are turned off", table: "LoopAlerts", comment: "Loop alerts: the Loop phone gets nothing because Loop's whole alert system is off (1: the phone's name)") }
    static var noPhoneGetsAlerts: String { String(localized: "No phone gets alerts from Loop now: not %@ and not any LoopFollow.", table: "LoopAlerts", comment: "Status: what it means that Loop's alert system is off (1: the Loop phone's name)") }
    static var loopPhoneOffFooter: String { String(localized: "To quiet only that phone, turn alerts from Loop on again and use «Mute Alerts…» instead. Then every LoopFollow still gets them.", table: "LoopAlerts", comment: "Loop alerts: footer under the Loop phone while Loop's whole alert system is off") }
    static var loopPhoneAlertsAsUsual: String { String(localized: "Alerts come as usual on %@", table: "LoopAlerts", comment: "Loop alerts: the Loop phone is not muted (1: the phone's name)") }
    static var loopPhoneMutedUntil: String { String(localized: "Muted on %1$@ until %2$@", table: "LoopAlerts", comment: "Loop alerts: the Loop phone's alerts are muted (1: the phone's name, 2: time)") }
    static var loopPhoneMutedUntilTurnedOn: String { String(localized: "Muted on %@ until you turn them on", table: "LoopAlerts", comment: "Loop alerts: the Loop phone's alerts are muted with no end (1: the phone's name)") }
    static var mutedBy: String { String(localized: "Muted by %@", table: "LoopAlerts", comment: "Loop alerts: who muted the Loop phone (1: name)") }
    static var muteAlerts: String { String(localized: "Mute Alerts…", table: "LoopAlerts", comment: "Loop alerts: menu with ways to mute the Loop phone") }
    static var muteOneHour: String { String(localized: "For 1 hour", table: "LoopAlerts", comment: "Loop alerts: mute the Loop phone for one hour") }
    static var muteThreeHours: String { String(localized: "For 3 hours", table: "LoopAlerts", comment: "Loop alerts: mute the Loop phone for three hours") }
    static var muteUntil: String { String(localized: "Until %@", table: "LoopAlerts", comment: "Loop alerts: mute the Loop phone until a time today (1: time, e.g. 17:00)") }
    static var muteUntilTurnedOn: String { String(localized: "Until I turn them on again", table: "LoopAlerts", comment: "Loop alerts: mute the Loop phone with no end") }
    static var turnOnAgain: String { String(localized: "Turn On Again", table: "LoopAlerts", comment: "Loop alerts: button that ends the mute on the Loop phone") }
    static var loopPhoneFooter: String { String(localized: "Muting only stops the alerts on that phone. Loop keeps watching, and every LoopFollow that has «Use alerts from Loop» on still gets them. Low and urgent low still come on that phone when Loop has no LoopFollow to send them to with sound.", table: "LoopAlerts", comment: "Loop alerts: footer under the Loop phone's mute") }
    static var alertsOnLoopPhone: String { String(localized: "Alerts on %@", table: "LoopAlerts", comment: "Loop alerts: link and title of the Loop phone's alerts (1: the phone's name)") }
    static var loopPhoneAlertsFooter: String { String(localized: "Tap an alert to choose what %@ gets by day and at night.", table: "LoopAlerts", comment: "Loop alerts: footer under the Loop phone's list of kinds (1: the phone's name)") }
    static var loopPhoneNightFooter: String { String(localized: "Day and night for the alerts on %@ follow this window. It is sent to Loop when you save.", table: "LoopAlerts", comment: "Loop alerts: footer under the Loop phone's night window (1: the phone's name)") }
    static var onLoopPhone: String { String(localized: "On %@", table: "LoopAlerts", comment: "Loop alerts: header above the Loop phone's day and night levels (1: the phone's name)") }
    static var loopPhoneLevelsFooter: String { String(localized: "Only %@. The choice is sent to Loop when you tap it.", table: "LoopAlerts", comment: "Loop alerts: footer under the Loop phone's day and night levels (1: the phone's name)") }
    static var levelOffInfoThere: String { String(localized: "No notification on that phone.", table: "LoopAlerts", comment: "Delivery level description for the Loop phone: off") }
    static var turnAlertsOffInLoop: String { String(localized: "Turn Off All Alerts from Loop…", table: "LoopAlerts", comment: "Loop alerts: button that turns off Loop's whole alert system, after a confirmation") }
    static var turnAlertsOnInLoop: String { String(localized: "Turn Alerts from Loop On Again", table: "LoopAlerts", comment: "Loop alerts: button that turns Loop's alert system on again") }
    static var turnAlertsOffTitle: String { String(localized: "Turn off all alerts from Loop?", table: "LoopAlerts", comment: "Loop alerts: title of the confirmation before Loop's alerts are turned off") }
    static var turnAlertsOffMessage: String { String(localized: "Then no phone gets alerts from Loop: not %@ and not any LoopFollow. It stays like that until someone turns them on again, here or in Loop.", table: "LoopAlerts", comment: "Loop alerts: what turning off Loop's alerts means (1: the Loop phone's name)") }
    static var turnOff: String { String(localized: "Turn Off", table: "LoopAlerts", comment: "Loop alerts: confirms turning off Loop's alerts") }
    static var cancel: String { String(localized: "Cancel", table: "LoopAlerts", comment: "Loop alerts: cancels a confirmation") }

    // The expired pod on Home (contract: pod quiet v1). The pod beeps; nothing here is an alarm.
    static var podExpiredBeepingTitle: String { String(localized: "The pod has expired and is beeping", table: "LoopAlerts", comment: "Home banner title: the pod is past 72 hours and its own alert is not confirmed") }
    static var podExpiredTitle: String { String(localized: "The pod has expired", table: "LoopAlerts", comment: "Home banner title: the pod is past 72 hours, its beeping is stopped") }
    static var podStopsAtTitle: String { String(localized: "The pod stops at %@", table: "LoopAlerts", comment: "Home banner title in the pod's last hour (1: time the pod stops delivering)") }
    static var podDeliversUntil: String { String(localized: "It delivers insulin until %@. Change the pod before then.", table: "LoopAlerts", comment: "Home banner: how long the expired pod still delivers (1: time)") }
    static var podNoInsulinAfter: String { String(localized: "After that it delivers no insulin. Change the pod before then.", table: "LoopAlerts", comment: "Home banner in the pod's last hour, under a title that says when the pod stops") }
    static var podStopBeeping: String { String(localized: "Stop the Beeping", table: "LoopAlerts", comment: "Home banner button: asks Loop to confirm the pod's alert so the pod stops beeping") }
    static var podAskSent: String { String(localized: "Sent", table: "LoopAlerts", comment: "Home banner button, disabled, after the ask was sent to Loop") }
    static var podAsked: String { String(localized: "Sent to Loop. Loop stops the beeping at its next run, within about 5 minutes.", table: "LoopAlerts", comment: "Home banner: the ask is sent and waits for Loop") }
    static var podNoAnswer: String { String(localized: "Loop hasn't answered. Try again, or stop the beeping in Loop.", table: "LoopAlerts", comment: "Home banner: 15 minutes after the ask Loop's state still doesn't answer it") }
    static var podFailed: String { String(localized: "Loop couldn't reach the pod at %@. Try again when the phone with Loop is near the pod.", table: "LoopAlerts", comment: "Home banner: Loop tried to stop the beeping and didn't reach the pod (1: time of the try)") }
    static var podQuiet: String { String(localized: "The beeping is stopped.", table: "LoopAlerts", comment: "Home banner: the pod's alert is confirmed, nothing known about who or when") }
    static var podQuietAt: String { String(localized: "The beeping was stopped at %@.", table: "LoopAlerts", comment: "Home banner: the pod's alert was confirmed (1: time)") }
    static var podQuietBy: String { String(localized: "The beeping was stopped by %1$@ at %2$@.", table: "LoopAlerts", comment: "Home banner: who confirmed the pod's alert from a LoopFollow (1: name, 2: time)") }
    static var podQuietInLoop: String { String(localized: "The beeping was stopped in Loop at %@.", table: "LoopAlerts", comment: "Home banner: the pod's alert was confirmed on the Loop phone itself (1: time)") }
    static var podBeepsAgainAt: String { String(localized: "It starts again at %@, the last hour before the pod stops.", table: "LoopAlerts", comment: "Home banner: when the stopped beeping starts again (1: time, one hour before the pod stops)") }
    static var podBeepsWhenStopped: String { String(localized: "When the pod stops at %@, it beeps until it is changed.", table: "LoopAlerts", comment: "Home banner in the pod's last hour with the beeping stopped (1: time the pod stops)") }
    static var podStopInLoop: String { String(localized: "The beeping can be stopped in Loop.", table: "LoopAlerts", comment: "Home banner without a button: this phone can't ask Loop, so the pod's alert must be confirmed in the Loop app") }
}
