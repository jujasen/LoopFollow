// LoopFollow
// LoopAlertsSettingsView.swift

import SwiftUI

extension LoopAlertKind {
    var name: String {
        switch self {
        case .urgentLow: return LoopAlertText.kindUrgentLow
        case .low: return LoopAlertText.kindLow
        case .high: return LoopAlertText.kindHigh
        case .notLooping: return LoopAlertText.kindNotLooping
        case .pumpFailure: return LoopAlertText.kindPumpFailure
        }
    }
}

extension LoopAlertSound {
    var name: String {
        switch self {
        case .always: return LoopAlertText.soundAlways
        case .day: return LoopAlertText.soundDay
        case .never: return LoopAlertText.soundNever
        }
    }
}

enum LoopAlertFormat {
    static var isMmol: Bool { Storage.shared.units.value != "mg/dL" }

    /// A glucose value (mg/dL) in the user's unit, with its unit.
    static func glucose(_ mgdl: Double) -> String {
        if isMmol {
            return Localizer.formatToLocalizedString(mgdl / 18.0182, maxFractionDigits: 1, minFractionDigits: 1) + " mmol/L"
        }
        return "\(Int(mgdl.rounded())) mg/dL"
    }

    static func glucoseValue(_ mgdl: Double) -> String {
        isMmol ? Localizer.formatToLocalizedString(mgdl / 18.0182, maxFractionDigits: 1, minFractionDigits: 1) : "\(Int(mgdl.rounded()))"
    }

    static func minutes(_ value: Int) -> String {
        String(format: LoopAlertText.minutes, value)
    }

    static func time(_ date: Date) -> String {
        DateFormatter.localizedString(from: date, dateStyle: .none, timeStyle: .short)
    }

    /// Today: the time. Otherwise the date and time.
    static func when(_ date: Date) -> String {
        Calendar.current.isDateInToday(date) ? time(date) : DateFormatter.localizedString(from: date, dateStyle: .short, timeStyle: .short)
    }
}

/// «Varsler fra Loop»: the switch, what this phone gets, the night, LoopFollow's own no-data
/// check, the rules everyone shares (sent to Loop) and whether Loop reaches this phone.
struct LoopAlertsSettingsView: View {
    @ObservedObject private var store = LoopAlertStore.shared
    @ObservedObject private var stored = Storage.shared.loopAlertSettings
    @State private var draft: [LoopAlertRule] = []
    @State private var draftBase: [LoopAlertRule] = []
    @State private var saving = false

    private var settings: LoopAlertSettings { stored.value }

    var body: some View {
        Form {
            Section {
                Toggle(LoopAlertText.useAlerts, isOn: binding(\.isOn))
            } footer: {
                Text(LoopAlertText.useAlertsFooter)
            }

            if settings.isOn {
                statusSection

                Section {
                    TextField(UIDevice.current.name, text: binding(\.person))
                        .textInputAutocapitalization(.words)
                } header: {
                    Text(LoopAlertText.yourName)
                } footer: {
                    Text(String(format: LoopAlertText.yourNameFooter, store.personName))
                }

                Section {
                    ForEach(LoopAlertKind.allCases) { kind in
                        deliveryRow(kind)
                    }
                } header: {
                    Text(LoopAlertText.thisPhone)
                } footer: {
                    Text(LoopAlertText.thisPhoneFooter)
                }

                Section(LoopAlertText.night) {
                    DatePicker(LoopAlertText.nightFrom, selection: nightBinding(\.start), displayedComponents: .hourAndMinute)
                    DatePicker(LoopAlertText.nightTo, selection: nightBinding(\.end), displayedComponents: .hourAndMinute)
                }

                Section {
                    Toggle(LoopAlertText.noDataToggle, isOn: binding(\.noDataIsOn))
                    if settings.noDataIsOn {
                        Stepper(value: binding(\.noDataMinutes), in: 10 ... 120, step: 5) {
                            LabeledContent(LoopAlertText.after, value: LoopAlertFormat.minutes(settings.noDataMinutes))
                        }
                        Picker(LoopAlertText.sound, selection: binding(\.noDataSound)) {
                            ForEach(LoopAlertSound.allCases) { Text($0.name).tag($0) }
                        }
                    }
                } header: {
                    Text(LoopAlertText.noDataSection)
                } footer: {
                    Text(LoopAlertText.noDataFooter)
                }

                rulesSection
            }
        }
        .navigationTitle(LoopAlertText.title)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await store.refresh(force: true)
            resetDraft()
            await store.ensureSubscription()
        }
        .onChange(of: store.state?.rules ?? []) {
            if draft == draftBase { resetDraft() }
        }
    }

    // MARK: Status

    @ViewBuilder
    private var statusSection: some View {
        Section {
            if let state = store.state {
                if state.enabled {
                    Label(LoopAlertText.alertsOnInLoop, systemImage: "checkmark.circle.fill")
                        .foregroundColor(.green)
                } else {
                    Label(LoopAlertText.alertsOffInLoop, systemImage: "bell.slash")
                        .foregroundColor(.orange)
                    Text(LoopAlertText.alertsOffInLoopHint)
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
            } else if store.loopDocumentMissing {
                Label(LoopAlertText.loopHasNoAlerts, systemImage: "exclamationmark.triangle")
                    .foregroundColor(.orange)
            }
            if let error = store.fetchError {
                Text(String(format: LoopAlertText.readError, error))
                    .font(.footnote)
                    .foregroundColor(.red)
            }

            switch store.subscription {
            case .off:
                EmptyView()
            case let .missing(reason), let .failed(reason):
                Label(reason, systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundColor(.orange)
            case .sending:
                Text(LoopAlertText.sending).foregroundColor(.secondary)
            case let .sent(date):
                Text(String(format: LoopAlertText.subscribed, LoopAlertFormat.when(date)))
                    .font(.footnote)
                    .foregroundColor(.secondary)
            }

            if store.state != nil {
                if let me = store.ownSubscriber {
                    if let error = me.error, !error.isEmpty {
                        Text(String(format: LoopAlertText.pushError, error))
                            .font(.footnote)
                            .foregroundColor(.red)
                    }
                    if let at = me.lastPushAt {
                        Text(String(format: LoopAlertText.lastPush, LoopAlertFormat.when(at), me.lastStatus ?? 0))
                            .font(.footnote)
                            .foregroundColor(.secondary)
                    } else {
                        Text(LoopAlertText.noPushYet)
                            .font(.footnote)
                            .foregroundColor(.secondary)
                    }
                } else if case .sent = store.subscription {
                    Text(LoopAlertText.notListed)
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
            }

            if settings.alarmsReplaced {
                Text(String(format: LoopAlertText.oldAlarmsOff, settings.replacedAlarmIDs.count))
                    .font(.footnote)
                    .foregroundColor(.secondary)
            }
        } header: {
            Text(LoopAlertText.status)
        } footer: {
            if settings.alarmsReplaced {
                Text(LoopAlertText.oldAlarmsOffFooter)
            }
        }
    }

    // MARK: This phone

    private func deliveryRow(_ kind: LoopAlertKind) -> some View {
        let value = settings.delivery(for: kind)
        return VStack(alignment: .leading, spacing: 4) {
            Toggle(kind.name, isOn: Binding(
                get: { value.receive },
                set: { on in store.update { $0.setDelivery(LoopAlertDelivery(receive: on, sound: value.sound), for: kind) } }
            ))
            if value.receive {
                Picker(kind.name, selection: Binding(
                    get: { value.sound },
                    set: { sound in store.update { $0.setDelivery(LoopAlertDelivery(receive: true, sound: sound), for: kind) } }
                )) {
                    ForEach(LoopAlertSound.allCases) { Text($0.name).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
        }
        .padding(.vertical, 2)
    }

    // MARK: Rules

    @ViewBuilder
    private var rulesSection: some View {
        if store.state != nil {
            Section {
                Text(LoopAlertText.rulesIntro)
                    .font(.footnote)
                    .foregroundColor(.secondary)
            } header: {
                Text(LoopAlertText.rulesSection)
            }
            ForEach($draft) { $rule in
                Section(rule.kind.name) {
                    if rule.kind != .urgentLow {
                        Toggle(LoopAlertText.on, isOn: $rule.isOn)
                    }
                    if rule.isOn || rule.kind == .urgentLow {
                        if rule.kind.hasThreshold {
                            Stepper(value: $rule.threshold, in: thresholdRange(rule.kind), step: LoopAlertFormat.isMmol ? 1.8018 : 1) {
                                LabeledContent(rule.kind == .high ? LoopAlertText.above : LoopAlertText.below, value: LoopAlertFormat.glucose(rule.threshold))
                            }
                        }
                        if rule.kind != .pumpFailure {
                            Stepper(value: $rule.delay, in: 0 ... 120, step: 5) {
                                LabeledContent(LoopAlertText.lastsAtLeast, value: LoopAlertFormat.minutes(rule.delay))
                            }
                        }
                        Stepper(value: $rule.repeat, in: rule.kind == .urgentLow ? 5 ... 15 : 0 ... 120, step: 5) {
                            LabeledContent(LoopAlertText.repeatLabel, value: rule.repeat == 0 ? LoopAlertText.never : LoopAlertFormat.minutes(rule.repeat))
                        }
                        Stepper(value: $rule.quiet, in: rule.kind == .urgentLow ? 5 ... 15 : 5 ... 240, step: 5) {
                            LabeledContent(LoopAlertText.quietLabel, value: LoopAlertFormat.minutes(rule.quiet))
                        }
                    }
                }
            }
            Section {
                Button {
                    saving = true
                    Task {
                        if await store.sendRules(draft) {
                            draftBase = draft
                        }
                        saving = false
                    }
                } label: {
                    HStack {
                        Text(LoopAlertText.saveInLoop)
                        if saving { Spacer(); ProgressView() }
                    }
                }
                .disabled(saving || draft == draftBase)
                if let message = store.rulesMessage {
                    Text(message).font(.footnote).foregroundColor(.secondary)
                }
            } footer: {
                Text(LoopAlertText.rulesFooter)
            }
        } else {
            Section(LoopAlertText.rulesSection) {
                Text(LoopAlertText.rulesUnknown).foregroundColor(.secondary)
            }
        }
    }

    private func thresholdRange(_ kind: LoopAlertKind) -> ClosedRange<Double> {
        switch kind {
        case .urgentLow: return 40 ... 70
        case .low: return 60 ... 100
        default: return 160 ... 400
        }
    }

    private func resetDraft() {
        let rules = (store.state?.rules ?? LoopAlertRule.defaults).map { $0.clamped() }
        draft = rules
        draftBase = rules
    }

    // MARK: Bindings

    private func binding<T>(_ keyPath: WritableKeyPath<LoopAlertSettings, T>) -> Binding<T> {
        Binding(
            get: { stored.value[keyPath: keyPath] },
            set: { value in store.update { $0[keyPath: keyPath] = value } }
        )
    }

    private func nightBinding(_ keyPath: WritableKeyPath<LoopAlertNight, Int>) -> Binding<Date> {
        Binding(
            get: {
                let minutes = stored.value.night[keyPath: keyPath]
                return Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: Date()) ?? Date()
            },
            set: { date in
                let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                store.update { $0.night[keyPath: keyPath] = (parts.hour ?? 0) * 60 + (parts.minute ?? 0) }
            }
        )
    }
}
