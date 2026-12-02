// LoopFollow
// LoopAlertAlarms.swift

#if canImport(AlarmKit) && !targetEnvironment(macCatalyst)
    import ActivityKit
    import AlarmKit
    import AppIntents
    import SwiftUI
#endif
import CryptoKit
import Foundation

/// Whether this phone may ring an alarm (AlarmKit) for Loop's alerts.
enum LoopAlertAlarmAuthorization: Equatable {
    /// Below iOS 26: the notification with its melody is what there is.
    case unsupported
    case notDetermined
    case authorized
    case denied
}

/// Loop's alert as an alarm on this phone (contract: alerts v2 §3): when a push says firing and
/// this phone is on Alarm, AlarmKit plays the kind's melody until someone stops it, also on silent
/// and in Focus. «Stopp» only silences; «Åpne» opens LoopFollow and confirms the episode. One
/// alarm per kind; a confirmation, or Loop saying someone saw it or it ended, takes it away.
@MainActor
enum LoopAlertAlarms {
    /// The last alarm rung per kind, so the same push arriving twice (woken in the background and
    /// shown in the foreground) rings once.
    private static var lastRung: [String: (alertID: String, at: Date)] = [:]

    /// A stable id per kind, so an alarm set before a relaunch can still be stopped.
    nonisolated static func alarmID(kind: String) -> UUID {
        var bytes = Array(SHA256.hash(data: Data(("loopAlert.alarm." + kind).utf8)).prefix(16))
        bytes[6] = (bytes[6] & 0x0F) | 0x50
        bytes[8] = (bytes[8] & 0x3F) | 0x80
        return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                           bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
    }

    static var authorization: LoopAlertAlarmAuthorization {
        #if canImport(AlarmKit) && !targetEnvironment(macCatalyst)
            if #available(iOS 26.0, *) {
                switch AlarmKit.AlarmManager.shared.authorizationState {
                case .authorized: return .authorized
                case .denied: return .denied
                case .notDetermined: return .notDetermined
                @unknown default: return .notDetermined
                }
            }
        #endif
        return .unsupported
    }

    /// Asks once, in the foreground.
    @discardableResult
    static func requestAuthorization() async -> LoopAlertAlarmAuthorization {
        #if canImport(AlarmKit) && !targetEnvironment(macCatalyst)
            if #available(iOS 26.0, *) {
                guard authorization == .notDetermined else { return authorization }
                do {
                    _ = try await AlarmKit.AlarmManager.shared.requestAuthorization()
                } catch {
                    LogManager.shared.log(category: .alarm, message: "AlarmKit authorization failed: \(error.localizedDescription)")
                }
                LogManager.shared.log(category: .alarm, message: "AlarmKit authorization: \(authorization)")
                return authorization
            }
        #endif
        return .unsupported
    }

    /// A firing push for a phone on Alarm: rings the kind's alarm a second from now. Returns
    /// whether it was set.
    @discardableResult
    static func ring(_ push: LoopAlertPush, now: Date = Date()) async -> Bool {
        guard push.wantsAlarm, authorization == .authorized else { return false }
        if let last = lastRung[push.kind], last.alertID == push.id, now.timeIntervalSince(last.at) < 30 {
            return true
        }
        lastRung[push.kind] = (push.id, now)
        #if canImport(AlarmKit) && !targetEnvironment(macCatalyst)
            if #available(iOS 26.0, *) {
                let kind = push.alertKind
                let id = alarmID(kind: push.kind)
                try? AlarmKit.AlarmManager.shared.cancel(id: id)
                let title = push.title ?? kind?.name ?? LoopAlertText.title
                let open = AlarmButton(text: LocalizedStringResource("Open", table: "LoopAlerts", comment: "Alarm button: opens LoopFollow and confirms"), textColor: .white, systemImageName: "checkmark.circle.fill")
                let alert: AlarmPresentation.Alert
                if #available(iOS 26.1, *) {
                    alert = AlarmPresentation.Alert(title: LocalizedStringResource(stringLiteral: title), secondaryButton: open, secondaryButtonBehavior: .custom)
                } else {
                    let stop = AlarmButton(text: LocalizedStringResource("Stop", table: "LoopAlerts", comment: "Alarm button: silences the alarm"), textColor: .white, systemImageName: "stop.circle")
                    alert = AlarmPresentation.Alert(title: LocalizedStringResource(stringLiteral: title), stopButton: stop, secondaryButton: open, secondaryButtonBehavior: .custom)
                }
                let attributes = AlarmAttributes<LoopAlertAlarmMetadata>(
                    presentation: AlarmPresentation(alert: alert),
                    metadata: LoopAlertAlarmMetadata(alertID: push.id, kind: push.kind),
                    tintColor: kind?.isLow == true ? .red : .orange
                )
                let configuration = AlarmKit.AlarmManager.AlarmConfiguration<LoopAlertAlarmMetadata>(
                    schedule: .fixed(now.addingTimeInterval(1)),
                    attributes: attributes,
                    stopIntent: nil,
                    secondaryIntent: LoopAlertConfirmIntent(alertID: push.id, kind: push.kind),
                    sound: .named(kind?.melody ?? LoopAlertKind.notLooping.melody)
                )
                do {
                    _ = try await AlarmKit.AlarmManager.shared.schedule(id: id, configuration: configuration)
                    LogManager.shared.log(category: .alarm, message: "Loop alert \(push.id): alarm set")
                    return true
                } catch {
                    LogManager.shared.log(category: .alarm, message: "Loop alert \(push.id): alarm failed: \(error.localizedDescription)")
                }
            }
        #endif
        return false
    }

    /// Stops and removes the kind's alarm: someone confirmed, or the episode is over.
    static func silence(kind: String) {
        lastRung[kind] = nil
        #if canImport(AlarmKit) && !targetEnvironment(macCatalyst)
            if #available(iOS 26.0, *) {
                let id = alarmID(kind: kind)
                try? AlarmKit.AlarmManager.shared.stop(id: id)
                try? AlarmKit.AlarmManager.shared.cancel(id: id)
            }
        #endif
    }
}

#if canImport(AlarmKit) && !targetEnvironment(macCatalyst)
    @available(iOS 26.0, *)
    struct LoopAlertAlarmMetadata: AlarmMetadata {
        var alertID: String
        var kind: String
    }

    /// «Åpne» on the alarm: opens LoopFollow and confirms the episode, as a tap on the push does.
    struct LoopAlertConfirmIntent: LiveActivityIntent {
        static var title: LocalizedStringResource = LocalizedStringResource("Confirm Loop Alert", table: "LoopAlerts", comment: "App intent title")
        static var openAppWhenRun: Bool = true
        static var isDiscoverable: Bool = false

        @Parameter(title: LocalizedStringResource("Alert", table: "LoopAlerts", comment: "App intent parameter"))
        var alertID: String

        @Parameter(title: LocalizedStringResource("Kind", table: "LoopAlerts", comment: "App intent parameter"))
        var kind: String

        init() {}

        init(alertID: String, kind: String) {
            self.alertID = alertID
            self.kind = kind
        }

        @MainActor
        func perform() async throws -> some IntentResult {
            LogManager.shared.log(category: .alarm, message: "Loop alert \(alertID): confirmed from the alarm")
            LoopAlertStore.shared.acknowledge(alertID: alertID, kind: kind)
            Observable.shared.selectedTabIndex.value = 0
            return .result()
        }
    }
#endif
