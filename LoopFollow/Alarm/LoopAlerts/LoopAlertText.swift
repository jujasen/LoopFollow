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
    static var soundAlways: String { String(localized: "Sound always", table: "LoopAlerts", comment: "Sound choice") }
    static var soundDay: String { String(localized: "Day only", table: "LoopAlerts", comment: "Sound choice: sound outside the night window") }
    static var soundNever: String { String(localized: "No sound", table: "LoopAlerts", comment: "Sound choice") }
    static var title: String { String(localized: "Alerts from Loop", table: "LoopAlerts", comment: "Screen title") }
    static var useAlerts: String { String(localized: "Use alerts from Loop", table: "LoopAlerts", comment: "Master switch") }
    static var useAlertsFooter: String { String(localized: "Loop on Walter's phone decides when to alert and sends a push here. Tap the alert to confirm that you have seen it. Then it stops repeating for the others too.", table: "LoopAlerts", comment: "Under the master switch") }
    static var yourName: String { String(localized: "Your name", table: "LoopAlerts", comment: "Field label") }
    static var yourNameFooter: String { String(localized: "The others see «%@ has seen it» when you confirm.", table: "LoopAlerts", comment: "Under the name (1: the name)") }
    static var sound: String { String(localized: "Sound", table: "LoopAlerts", comment: "Picker label") }
    static var rulesIntro: String { String(localized: "These rules decide when Loop alerts, for everyone who follows. Changes are sent to Loop.", table: "LoopAlerts", comment: "Above the shared rules") }
    static var thisPhone: String { String(localized: "This phone", table: "LoopAlerts", comment: "Section") }
    static var thisPhoneFooter: String { String(localized: "What this phone gets. Everything comes as a time-sensitive notification, with or without sound.", table: "LoopAlerts", comment: "Section footer") }
    static var night: String { String(localized: "Night", table: "LoopAlerts", comment: "Section") }
    static var nightFrom: String { String(localized: "Night from", table: "LoopAlerts", comment: "Time picker") }
    static var nightTo: String { String(localized: "Night to", table: "LoopAlerts", comment: "Time picker") }
    static var noDataSection: String { String(localized: "No new readings", table: "LoopAlerts", comment: "Section") }
    static var noDataToggle: String { String(localized: "Alert when no new readings come", table: "LoopAlerts", comment: "Toggle") }
    static var after: String { String(localized: "After", table: "LoopAlerts", comment: "Stepper label") }
    static var noDataFooter: String { String(localized: "LoopFollow checks this itself, because Loop can't alert when Walter's phone is off or without network.", table: "LoopAlerts", comment: "Section footer") }
    static var rulesSection: String { String(localized: "Rules (the same for everyone)", table: "LoopAlerts", comment: "Section") }
    static var on: String { String(localized: "On", table: "LoopAlerts", comment: "Toggle") }
    static var below: String { String(localized: "Below", table: "LoopAlerts", comment: "Threshold label") }
    static var above: String { String(localized: "Above", table: "LoopAlerts", comment: "Threshold label") }
    static var lastsAtLeast: String { String(localized: "Lasts at least", table: "LoopAlerts", comment: "Delay label") }
    static var repeatLabel: String { String(localized: "Repeat until confirmed", table: "LoopAlerts", comment: "Repeat label") }
    static var never: String { String(localized: "Never", table: "LoopAlerts", comment: "Repeat: never") }
    static var quietLabel: String { String(localized: "Quiet after confirmed", table: "LoopAlerts", comment: "Quiet label") }
    static var saveInLoop: String { String(localized: "Save in Loop", table: "LoopAlerts", comment: "Button") }
    static var rulesFooter: String { String(localized: "Urgent low can't be turned off and is quiet for at most 15 minutes. An alert comes again at once if it gets worse.", table: "LoopAlerts", comment: "Section footer") }
    static var rulesUnknown: String { String(localized: "The rules show up when Loop has put its alerts in Nightscout.", table: "LoopAlerts", comment: "Rules section without Loop's document") }
    static var status: String { String(localized: "Status", table: "LoopAlerts", comment: "Section") }
    static var loopHasNoAlerts: String { String(localized: "Loop has no alerts in Nightscout yet. It needs a newer Loop build.", table: "LoopAlerts", comment: "Status") }
    static var alertsOffInLoop: String { String(localized: "Alerts are turned off in Loop", table: "LoopAlerts", comment: "Status") }
    static var alertsOffInLoopHint: String { String(localized: "Your old alarms stay as they are until alerts are turned on in Loop (Loop → Settings → Alerts).", table: "LoopAlerts", comment: "Status hint") }
    static var alertsOnInLoop: String { String(localized: "Alerts are on in Loop", table: "LoopAlerts", comment: "Status") }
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
}
