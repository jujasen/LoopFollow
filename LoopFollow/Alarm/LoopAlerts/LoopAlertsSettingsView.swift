// LoopFollow
// LoopAlertsSettingsView.swift

import SwiftUI

extension LoopAlertKind {
    var name: String {
        switch self {
        case .urgentLow: return LoopAlertText.kindUrgentLow
        case .low: return LoopAlertText.kindLow
        case .fallingFast: return LoopAlertText.kindFallingFast
        case .high: return LoopAlertText.kindHigh
        case .notLooping: return LoopAlertText.kindNotLooping
        case .pumpFailure: return LoopAlertText.kindPumpFailure
        }
    }
}

extension LoopAlertLevel {
    var name: String {
        switch self {
        case .alarm: return LoopAlertText.levelAlarm
        case .sound: return LoopAlertText.levelSound
        case .silent: return LoopAlertText.levelSilent
        case .off: return LoopAlertText.levelOff
        }
    }

    var info: String {
        switch self {
        case .alarm: return LoopAlertText.levelAlarmInfo
        case .sound: return LoopAlertText.levelSoundInfo
        case .silent: return LoopAlertText.levelSilentInfo
        case .off: return LoopAlertText.levelOffInfo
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

    /// A fall rate (mg/dL per minute) in the user's unit: «0,17 mmol/L/min».
    static func rate(_ mgdlPerMinute: Double) -> String {
        let value = isMmol
            ? Localizer.formatToLocalizedString(mgdlPerMinute / 18.0182, maxFractionDigits: 2, minFractionDigits: 2) + " mmol/L"
            : Localizer.formatToLocalizedString(mgdlPerMinute, maxFractionDigits: 1, minFractionDigits: 0) + " mg/dL"
        return String(format: LoopAlertText.perMinute, value)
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

    /// Minutes after midnight as a clock time: "22:00".
    static func clock(_ minutes: Int) -> String {
        String(format: "%02d:%02d", minutes / 60, minutes % 60)
    }

    /// The rule in one line: «< 3,0 mmol/L», «Faller 0,17 mmol/L/min · under 10,0 mmol/L».
    static func ruleSummary(_ rule: LoopAlertRule) -> String? {
        switch rule.kind {
        case .urgentLow, .low: return "< " + glucose(rule.threshold)
        case .high: return "> " + glucose(rule.threshold)
        case .fallingFast:
            let fall = String(format: LoopAlertText.fallingBy, rate(rule.rate ?? 3))
            if rule.threshold >= LoopAlertRule.fallingFastAnyLevel { return fall }
            return fall + " · " + String(format: LoopAlertText.belowLower, glucose(rule.threshold))
        case .notLooping:
            return rule.delay > 0 ? minutes(rule.delay) : nil
        case .pumpFailure:
            return nil
        }
    }

    /// This phone's levels in one line: «Alarm dag og natt», «Lyd om dagen, Uten lyd om natten».
    static func deliverySummary(_ delivery: LoopAlertDelivery) -> String {
        if delivery.isOff { return LoopAlertText.offOnThisPhone }
        if delivery.day == delivery.night { return String(format: LoopAlertText.dayAndNight, delivery.day.name) }
        return String(format: LoopAlertText.dayThenNight, delivery.day.name, delivery.night.name.lowercased())
    }

    /// One row per kind: «< 3,0 mmol/L · Alarm dag og natt», «Av på denne telefonen».
    static func kindSummary(rule: LoopAlertRule?, delivery: LoopAlertDelivery) -> String {
        if delivery.isOff { return LoopAlertText.offOnThisPhone }
        guard let rule else { return deliverySummary(delivery) }
        if !rule.isOn, rule.kind != .urgentLow { return LoopAlertText.offInLoop }
        return [ruleSummary(rule), deliverySummary(delivery)].compactMap { $0 }.joined(separator: " · ")
    }
}

/// «Varsler fra Loop»: the switch and status, your name, the night window, one row per kind (each
/// opening its own screen with this phone's levels and the rule for everyone), the alarm
/// permission and LoopFollow's own no-data check. Everything appears once.
struct LoopAlertsSettingsView: View {
    @ObservedObject private var store = LoopAlertStore.shared
    @ObservedObject private var stored = Storage.shared.loopAlertSettings
    @Environment(\.openURL) private var openURL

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
                    DatePicker(LoopAlertText.nightFrom, selection: nightBinding(\.start), displayedComponents: .hourAndMinute)
                    DatePicker(LoopAlertText.nightTo, selection: nightBinding(\.end), displayedComponents: .hourAndMinute)
                } header: {
                    Text(LoopAlertText.night)
                } footer: {
                    Text(LoopAlertText.nightFooter)
                }

                Section {
                    ForEach(LoopAlertKind.allCases) { kind in
                        NavigationLink {
                            LoopAlertKindView(kind: kind)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(kind.name)
                                Text(LoopAlertFormat.kindSummary(rule: store.state?.rule(kind), delivery: settings.delivery(for: kind)))
                                    .font(.footnote)
                                    .foregroundColor(.secondary)
                            }
                            .padding(.vertical, 1)
                        }
                    }
                } header: {
                    Text(LoopAlertText.alertsSection)
                } footer: {
                    Text(LoopAlertText.alertsSectionFooter)
                }

                if settings.usesAlarm {
                    alarmSection
                }

                noDataSection
            }
        }
        .navigationTitle(LoopAlertText.title)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await store.refresh(force: true)
            await store.ensureSubscription()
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

            if store.pendingAckCount > 0 {
                Text(String(format: LoopAlertText.pendingAcks, store.pendingAckCount))
                    .font(.footnote)
                    .foregroundColor(.orange)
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

    // MARK: Alarm permission

    private var alarmSection: some View {
        Section {
            switch store.alarmAuthorization {
            case .authorized:
                Label(LoopAlertText.alarmAllowed, systemImage: "alarm.fill")
                    .foregroundColor(.green)
            case .notDetermined:
                Button {
                    Task { await store.requestAlarmAuthorization() }
                } label: {
                    Label(LoopAlertText.allowAlarm, systemImage: "alarm")
                }
            case .denied:
                Label(LoopAlertText.alarmDenied, systemImage: "alarm.waves.left.and.right")
                    .foregroundColor(.orange)
                Button(LoopAlertText.openSettings) {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
            case .unsupported:
                Label(LoopAlertText.alarmUnsupported, systemImage: "alarm")
                    .foregroundColor(.secondary)
            }
        } header: {
            Text(LoopAlertText.alarmSection)
        } footer: {
            if store.alarmAuthorization != .authorized {
                Text(LoopAlertText.alarmFallbackFooter)
            }
        }
    }

    // MARK: No new readings

    private var noDataSection: some View {
        Section {
            Toggle(LoopAlertText.noDataToggle, isOn: binding(\.noDataIsOn))
            if settings.noDataIsOn {
                Stepper(value: binding(\.noDataMinutes), in: 10 ... 120, step: 5) {
                    LabeledContent(LoopAlertText.after, value: LoopAlertFormat.minutes(settings.noDataMinutes))
                }
                noDataLevelPicker(String(format: LoopAlertText.dayWindow, dayWindow), \.day)
                noDataLevelPicker(String(format: LoopAlertText.nightWindow, nightWindow), \.night)
            }
        } header: {
            Text(LoopAlertText.noDataSection)
        } footer: {
            Text(LoopAlertText.noDataLevelsFooter)
        }
    }

    private func noDataLevelPicker(_ title: String, _ keyPath: WritableKeyPath<LoopAlertDelivery, LoopAlertLevel>) -> some View {
        Picker(title, selection: Binding(
            get: { settings.noDataDelivery[keyPath: keyPath] },
            set: { level in
                store.update {
                    var value = $0.noDataDelivery
                    value[keyPath: keyPath] = level
                    $0.setNoData(value)
                }
            }
        )) {
            ForEach([LoopAlertLevel.sound, .silent]) { Text($0.name).tag($0) }
        }
    }

    private var dayWindow: String { "\(LoopAlertFormat.clock(settings.night.end))–\(LoopAlertFormat.clock(settings.night.start))" }
    private var nightWindow: String { "\(LoopAlertFormat.clock(settings.night.start))–\(LoopAlertFormat.clock(settings.night.end))" }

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

/// One kind: what this phone gets by day and at night, and the rule everyone shares.
struct LoopAlertKindView: View {
    let kind: LoopAlertKind

    @ObservedObject private var store = LoopAlertStore.shared
    @ObservedObject private var stored = Storage.shared.loopAlertSettings
    @State private var draft: LoopAlertRule
    @State private var draftBase: LoopAlertRule
    @State private var saving = false

    init(kind: LoopAlertKind) {
        self.kind = kind
        let rule = (LoopAlertStore.shared.state?.rule(kind) ?? .default(kind)).clamped()
        _draft = State(initialValue: rule)
        _draftBase = State(initialValue: rule)
    }

    private var settings: LoopAlertSettings { stored.value }
    private var delivery: LoopAlertDelivery { settings.delivery(for: kind) }
    private var loopKnowsKind: Bool { store.state?.knownKinds.contains(kind) ?? false }

    var body: some View {
        Form {
            levelSection(String(format: LoopAlertText.dayWindow, "\(LoopAlertFormat.clock(settings.night.end))–\(LoopAlertFormat.clock(settings.night.start))"), \.day, header: LoopAlertText.onThisPhone)
            levelSection(String(format: LoopAlertText.nightWindow, "\(LoopAlertFormat.clock(settings.night.start))–\(LoopAlertFormat.clock(settings.night.end))"), \.night, footer: LoopAlertText.onThisPhoneFooter)
            ruleSection
        }
        .navigationTitle(kind.name)
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: store.state?.rule(kind)) {
            if draft == draftBase { resetDraft() }
        }
    }

    // MARK: This phone

    private func levelSection(_ title: String, _ keyPath: WritableKeyPath<LoopAlertDelivery, LoopAlertLevel>, header: String? = nil, footer: String? = nil) -> some View {
        Section {
            ForEach(LoopAlertLevel.allCases) { level in
                Button {
                    var value = delivery
                    value[keyPath: keyPath] = level
                    store.update { $0.setDelivery(value, for: kind) }
                } label: {
                    HStack(alignment: .center, spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(level.name).foregroundColor(.primary)
                            Text(level.info)
                                .font(.footnote)
                                .foregroundColor(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                        if delivery[keyPath: keyPath] == level {
                            Image(systemName: "checkmark")
                                .foregroundColor(.accentColor)
                                .fontWeight(.semibold)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(delivery[keyPath: keyPath] == level ? .isSelected : [])
            }
        } header: {
            VStack(alignment: .leading, spacing: 4) {
                if let header {
                    Text(header).font(.headline).foregroundColor(.primary).textCase(nil)
                }
                Text(title)
            }
        } footer: {
            if let footer { Text(footer) }
        }
    }

    // MARK: Rule for everyone

    @ViewBuilder
    private var ruleSection: some View {
        if store.state == nil {
            Section(LoopAlertText.ruleForEveryone) {
                Text(LoopAlertText.rulesUnknown).foregroundColor(.secondary)
            }
        } else if !loopKnowsKind {
            Section(LoopAlertText.ruleForEveryone) {
                Text(LoopAlertText.loopNeedsUpdate).foregroundColor(.secondary)
            }
        } else {
            Section {
                if kind != .urgentLow {
                    Toggle(LoopAlertText.on, isOn: $draft.isOn)
                }
                if draft.isOn || kind == .urgentLow {
                    ruleFields
                }
                Button {
                    saving = true
                    Task {
                        if await store.sendRules(rulesToSend) {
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
            } header: {
                Text(LoopAlertText.ruleForEveryone)
            } footer: {
                Text(ruleFooter)
            }
        }
    }

    @ViewBuilder
    private var ruleFields: some View {
        switch kind {
        case .fallingFast:
            Picker(LoopAlertText.fallsBy, selection: Binding(get: { draft.rate ?? 3 }, set: { draft.rate = $0 })) {
                ForEach(LoopAlertRule.fallingFastRates, id: \.self) { rate in
                    Text(LoopAlertFormat.rate(rate)).tag(rate)
                }
                if let rate = draft.rate, !LoopAlertRule.fallingFastRates.contains(rate) {
                    Text(LoopAlertFormat.rate(rate)).tag(rate)
                }
            }
            Stepper(value: $draft.threshold, in: 100 ... 400, step: LoopAlertFormat.isMmol ? 9.0091 : 10) {
                LabeledContent(LoopAlertText.onlyBelow, value: draft.threshold >= LoopAlertRule.fallingFastAnyLevel ? LoopAlertText.atAnyLevel : LoopAlertFormat.glucose(draft.threshold))
            }
        case .urgentLow, .low, .high:
            Stepper(value: $draft.threshold, in: thresholdRange, step: LoopAlertFormat.isMmol ? 1.8018 : 1) {
                LabeledContent(kind == .high ? LoopAlertText.above : LoopAlertText.below, value: LoopAlertFormat.glucose(draft.threshold))
            }
        case .notLooping, .pumpFailure:
            EmptyView()
        }
        if kind != .pumpFailure, kind != .fallingFast {
            Stepper(value: $draft.delay, in: 0 ... 120, step: 5) {
                LabeledContent(LoopAlertText.lastsAtLeast, value: LoopAlertFormat.minutes(draft.delay))
            }
        }
        Stepper(value: $draft.repeat, in: kind == .urgentLow ? 5 ... 15 : 0 ... 120, step: 5) {
            LabeledContent(LoopAlertText.repeatLabel, value: draft.repeat == 0 ? LoopAlertText.never : LoopAlertFormat.minutes(draft.repeat))
        }
        Stepper(value: $draft.quiet, in: kind == .urgentLow ? 5 ... 15 : 5 ... 240, step: 5) {
            LabeledContent(LoopAlertText.quietLabel, value: LoopAlertFormat.minutes(draft.quiet))
        }
    }

    private var ruleFooter: String {
        switch kind {
        case .urgentLow: return LoopAlertText.ruleForEveryoneFooter + " " + LoopAlertText.rulesFooter
        case .fallingFast: return LoopAlertText.fallingFastFooter + " " + LoopAlertText.ruleForEveryoneFooter
        default: return LoopAlertText.ruleForEveryoneFooter
        }
    }

    private var thresholdRange: ClosedRange<Double> {
        switch kind {
        case .urgentLow: return 40 ... 70
        case .low: return 60 ... 100
        case .fallingFast: return 100 ... 400
        default: return 160 ... 400
        }
    }

    /// Loop's rules with this one changed; Loop takes the whole list.
    private var rulesToSend: [LoopAlertRule] {
        let rules = store.state?.rules ?? LoopAlertRule.defaults
        return rules.map { $0.kind == kind ? draft.clamped() : $0.clamped() }
    }

    private func resetDraft() {
        let rule = (store.state?.rule(kind) ?? .default(kind)).clamped()
        draft = rule
        draftBase = rule
    }
}
