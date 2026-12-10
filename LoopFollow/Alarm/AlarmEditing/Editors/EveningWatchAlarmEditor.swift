// LoopFollow
// EveningWatchAlarmEditor.swift

import SwiftUI

/// The alarm for Loop's high watch (the evening watch, in the code), and Loop's own settings for
/// it: to read, and with a Loop that takes them from LoopFollow, to change («Endre i Loop»).
struct EveningWatchAlarmEditor: View {
    @Binding var alarm: Alarm
    @ObservedObject private var loopSettings = Storage.shared.eveningWatchLoopSettings
    /// What was sent to Loop from here shows at once, before Loop's profile has it.
    @ObservedObject private var remote = EveningWatchRemoteStore.shared

    var body: some View {
        Group {
            InfoBanner(text: EveningWatchText.explanation, alarmType: alarm.type)

            AlarmGeneralSection(alarm: $alarm)

            Section(
                header: Text(String(localized: "In Loop", table: "EveningWatch", comment: "Section header: the evening watch's settings in Loop")),
                footer: Text(EveningWatchText.declineReachesLoop)
            ) {
                if let settings = remote.shown(loopSettings.value) {
                    row(String(localized: "Mode", table: "EveningWatch", comment: "Evening watch setting"), EveningWatchText.mode(settings.mode))
                    if let follows = settings.followsAI {
                        row(String(localized: "Follows the AI", table: "EveningWatch", comment: "High watch setting: follows the insight AI's assessment"), follows ? String(localized: "Yes", table: "EveningWatch", comment: "A setting that is on") : String(localized: "No", table: "EveningWatch", comment: "A setting that is off"))
                    }
                    if settings.allDay == true {
                        row(String(localized: "When", table: "EveningWatch", comment: "High watch setting: when it watches"), String(localized: "Around the clock", table: "EveningWatch", comment: "High watch setting: it watches all day and night"))
                        if settings.mode == .automatic, let start = settings.start, let end = settings.end {
                            row(String(localized: "Gives by itself", table: "EveningWatch", comment: "Evening watch mode in Loop"), "\(EveningWatchText.clock(start))–\(EveningWatchText.clock(end))")
                        }
                    } else if let start = settings.start, let end = settings.end {
                        row(String(localized: "Evening", table: "EveningWatch", comment: "Evening watch setting: the window"), "\(EveningWatchText.clock(start))–\(EveningWatchText.clock(end))")
                    }
                    if let rising = settings.risingFromMmol, let high = settings.highFromMmol {
                        row(String(localized: "Rising from / high from", table: "EveningWatch", comment: "Evening watch setting: the two glucose limits"), "\(EveningWatchText.mmol(rising)) / \(EveningWatchText.mmol(high))")
                    }
                    if let late = settings.lateFrom {
                        row(String(localized: "Late from", table: "EveningWatch", comment: "Evening watch setting"), EveningWatchText.clock(late))
                    }
                    if let units = settings.learnedUnits ?? settings.startUnits {
                        row(String(localized: "Dose at 12", table: "EveningWatch", comment: "Evening watch setting: the dose at 12 mmol/L"), EveningWatchText.unitsWithUnit(units))
                    }
                    if let perEvening = settings.maximumPerEvening, let doses = settings.dosesPerEvening {
                        row(settings.allDay == true ? String(localized: "At most per 6 hours", table: "EveningWatch", comment: "High watch setting around the clock") : String(localized: "At most per evening", table: "EveningWatch", comment: "Evening watch setting"), "\(EveningWatchText.unitsWithUnit(perEvening)) · \(doses)×")
                    }
                    if let iob = settings.maximumIOB {
                        row(String(localized: "Insulin on board under", table: "EveningWatch", comment: "Evening watch setting"), EveningWatchText.unitsWithUnit(iob))
                    }
                    if settings.canChangeFromHere {
                        NavigationLink(EveningWatchText.changeInLoop) {
                            EveningWatchRemoteSettingsView()
                        }
                        if remote.isWaitingForLoop {
                            Text(EveningWatchText.sent)
                                .font(.footnote)
                                .foregroundColor(.secondary)
                        }
                    } else {
                        Text(EveningWatchText.updateLoopToChange)
                            .font(.footnote)
                            .foregroundColor(.secondary)
                    }
                } else {
                    Text(EveningWatchText.notUploaded)
                        .foregroundColor(.secondary)
                }
                NavigationLink(String(localized: "What it has done", table: "EveningWatch", comment: "Opens the evening watch's log")) {
                    EveningWatchLogView()
                }
            }

            Section(
                header: Text(String(localized: "Notification", table: "EveningWatch", comment: "Section header: how the evening watch notifies")),
                footer: Text(EveningWatchText.plainNotification)
            ) {
                AlarmEnumMenuPicker(
                    title: String(localized: "Sound", table: "EveningWatch", comment: "Evening watch setting: when the notification makes a sound"),
                    selection: $alarm.playSoundOption,
                    allowed: PlaySoundOption.allowed(for: alarm.activeOption)
                )
            }
        }
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value).foregroundColor(.secondary)
        }
    }
}
