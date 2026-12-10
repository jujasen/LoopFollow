// LoopFollow
// LoopAlertsSettingsView.swift

import Combine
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
        case .critical: return LoopAlertText.levelCritical
        case .sound: return LoopAlertText.levelSound
        case .silent: return LoopAlertText.levelSilent
        case .off: return LoopAlertText.levelOff
        }
    }

    var info: String {
        switch self {
        case .critical: return LoopAlertText.levelCriticalInfo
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
    static func deliverySummary(_ delivery: LoopAlertDelivery, off: String = LoopAlertText.offOnThisPhone) -> String {
        if delivery.isOff { return off }
        if delivery.day == delivery.night { return String(format: LoopAlertText.dayAndNight, delivery.day.name) }
        return String(format: LoopAlertText.dayThenNight, delivery.day.name, delivery.night.name.lowercased())
    }

    /// The Loop phone as Loop names it («Walters telefon»), or «Loop-telefonen».
    static func loopPhoneName(_ state: LoopAlertState?) -> String {
        let name = state?.loopPhonePerson?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return name.isEmpty ? LoopAlertText.loopPhoneFallback : name
    }

    /// A name at the start of a line or as a header: the first letter in upper case.
    static func capitalized(_ text: String) -> String {
        text.prefix(1).uppercased() + text.dropFirst()
    }

    /// «Dempet på Walters telefon til 17:00», or until someone turns them on again.
    static func muteStatus(_ mute: LoopAlertState.Mute, name: String) -> String {
        if let until = mute.until {
            return String(format: LoopAlertText.loopPhoneMutedUntil, name, when(until))
        }
        return String(format: LoopAlertText.loopPhoneMutedUntilTurnedOn, name)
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
/// opening its own screen with this phone's levels and the rule for everyone), whether critical
/// alerts get through, and LoopFollow's own no-data check. Everything appears once.
struct LoopAlertsSettingsView: View {
    @ObservedObject private var store = LoopAlertStore.shared
    @ObservedObject private var stored = Storage.shared.loopAlertSettings
    @Environment(\.openURL) private var openURL
    @State private var confirmsTurnOffInLoop = false
    /// Ticks every half minute, so a mute that runs out, or «Until 17:00», doesn't stay on screen.
    @State private var now = Date()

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

                loopPhoneSection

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

                if settings.usesCritical {
                    criticalSection
                }

                noDataSection
            }
        }
        .navigationTitle(LoopAlertText.title)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await store.refreshCriticalAlerts()
            await store.refresh(force: true)
            await store.ensureSubscription()
        }
        .onReceive(Timer.publish(every: 30, on: .main, in: .common).autoconnect()) { now = $0 }
        // An alert, not a confirmation dialog: on iOS 26 a dialog over a form lets taps through.
        .alert(LoopAlertText.turnAlertsOffTitle, isPresented: $confirmsTurnOffInLoop) {
            Button(LoopAlertText.turnOff, role: .destructive) {
                Task { await store.setAlertsEnabledInLoop(false) }
            }
            Button(LoopAlertText.cancel, role: .cancel) {}
        } message: {
            Text(String(format: LoopAlertText.turnAlertsOffMessage, LoopAlertFormat.loopPhoneName(store.state)))
        }
    }

    // MARK: Status

    @ViewBuilder
    private var statusSection: some View {
        Section {
            if let state = store.shownState {
                if state.enabled {
                    Label(LoopAlertText.alertsOnInLoop, systemImage: "checkmark.circle.fill")
                        .foregroundColor(.green)
                    if state.acceptsRemote(.enabled) {
                        Button(LoopAlertText.turnAlertsOffInLoop, role: .destructive) {
                            confirmsTurnOffInLoop = true
                        }
                        .disabled(store.isSendingRemote)
                    }
                } else {
                    Label(LoopAlertText.alertsOffInLoop, systemImage: "bell.slash")
                        .foregroundColor(.orange)
                    Text(String(format: LoopAlertText.noPhoneGetsAlerts, LoopAlertFormat.loopPhoneName(state)))
                        .font(.footnote)
                    Text(LoopAlertText.alertsOffInLoopHint)
                        .font(.footnote)
                        .foregroundColor(.secondary)
                    if state.acceptsRemote(.enabled) {
                        Button(LoopAlertText.turnAlertsOnInLoop) {
                            Task { await store.setAlertsEnabledInLoop(true) }
                        }
                        .disabled(store.isSendingRemote)
                    }
                }
                LoopAlertRemoteNote(part: .enabled, isWaiting: store.remoteOverlay.enabled != nil)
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

    // MARK: The Loop phone

    /// The phone Loop runs on: whether its own notifications are muted, and what it gets per kind.
    /// Only with a Loop that takes these from LoopFollow.
    @ViewBuilder
    private var loopPhoneSection: some View {
        if let state = store.shownState {
            let name = LoopAlertFormat.loopPhoneName(state)
            if state.acceptsRemote(.loopPhone) {
                Section {
                    if state.acceptsRemote(.mute) {
                        loopPhoneMuteRows(state, name: name, now: max(now, Date()))
                        LoopAlertRemoteNote(part: .mute, isWaiting: store.remoteOverlay.mute != nil)
                    }
                    NavigationLink(String(format: LoopAlertText.alertsOnLoopPhone, name)) {
                        LoopAlertLoopPhoneView()
                    }
                } header: {
                    Text(LoopAlertFormat.capitalized(name))
                } footer: {
                    if !state.enabled {
                        Text(LoopAlertText.loopPhoneOffFooter)
                    } else if state.acceptsRemote(.mute) {
                        Text(LoopAlertText.loopPhoneFooter)
                    }
                }
            } else {
                Section {
                    Text(LoopAlertText.loopPhoneNeedsUpdate)
                        .font(.footnote)
                        .foregroundColor(.secondary)
                } header: {
                    Text(LoopAlertFormat.capitalized(name))
                }
            }
        }
    }

    @ViewBuilder
    private func loopPhoneMuteRows(_ state: LoopAlertState, name: String, now: Date) -> some View {
        if case .off = state.loopPhoneAlerts(at: now) {
            // Loop's whole alert system is off: nothing comes on that phone, muted or not, so
            // the row must not say «as usual» and there is nothing to mute.
            Label(String(format: LoopAlertText.loopPhoneAlertsOff, name), systemImage: "bell.slash")
                .foregroundColor(.orange)
        } else if let mute = state.activeMute(at: now) {
            VStack(alignment: .leading, spacing: 2) {
                Label(LoopAlertFormat.muteStatus(mute, name: name), systemImage: "bell.slash.fill")
                    .foregroundColor(.orange)
                if let by = mute.by {
                    Text(String(format: LoopAlertText.mutedBy, by))
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
            }
            Button(LoopAlertText.turnOnAgain) {
                Task { await store.unmuteLoopPhone() }
            }
            .disabled(store.isSendingRemote)
        } else {
            Label(String(format: LoopAlertText.loopPhoneAlertsAsUsual, name), systemImage: "bell.fill")
            Menu(LoopAlertText.muteAlerts) {
                Button(LoopAlertText.muteOneHour) { mute(until: Date().addingTimeInterval(3600)) }
                Button(LoopAlertText.muteThreeHours) { mute(until: Date().addingTimeInterval(3 * 3600)) }
                if let five = LoopAlertMuteRequest.fivePM(now: now) {
                    Button(String(format: LoopAlertText.muteUntil, LoopAlertFormat.time(five))) { mute(until: five) }
                }
                Button(LoopAlertText.muteUntilTurnedOn) { mute(until: nil) }
            }
            .disabled(store.isSendingRemote)
        }
    }

    private func mute(until: Date?) {
        Task { await store.muteLoopPhone(until: until) }
    }

    // MARK: Critical alerts

    private var criticalSection: some View {
        Section {
            switch store.criticalAlerts {
            case .enabled:
                Label(LoopAlertText.criticalOn, systemImage: "exclamationmark.triangle.fill")
                    .foregroundColor(.green)
            case .notSupported:
                Label(LoopAlertText.criticalNotSupported, systemImage: "info.circle")
                    .font(.footnote)
                    .foregroundColor(.secondary)
            case .disabled:
                Label(LoopAlertText.criticalOff, systemImage: "bell.slash")
                    .foregroundColor(.orange)
                Button(LoopAlertText.openSettings) {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
            case .unknown:
                ProgressView()
            }
        } header: {
            Text(LoopAlertText.criticalSection)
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

// MARK: - Loop's own settings, changed from here

/// Under a control that sends to Loop: why the last send failed, or that it is sent and Loop takes
/// it after its next run.
struct LoopAlertRemoteNote: View {
    let part: LoopAlertRemotePart
    /// Something of this part is sent and not in Loop's state yet.
    let isWaiting: Bool

    @ObservedObject private var store = LoopAlertStore.shared

    var body: some View {
        if let problem = store.remoteProblem, problem.part == part {
            Label(problem.message, systemImage: "exclamationmark.triangle")
                .font(.footnote)
                .foregroundColor(.orange)
        } else if isWaiting {
            Text(LoopAlertText.remoteSent)
                .font(.footnote)
                .foregroundColor(.secondary)
        }
    }
}

/// «Varsler på Walters telefon»: what the Loop phone gets per kind, and its night window. Loop
/// keeps these; every change here is a message to Loop, which uses it after its next run.
struct LoopAlertLoopPhoneView: View {
    @ObservedObject private var store = LoopAlertStore.shared
    @State private var night = LoopAlertNight.default
    @State private var nightBase: LoopAlertNight?

    private var state: LoopAlertState? { store.shownState }
    private var name: String { LoopAlertFormat.loopPhoneName(state) }

    var body: some View {
        Form {
            if let state, state.acceptsRemote(.loopPhone) {
                Section {
                    ForEach(LoopAlertKind.allCases.filter { state.knownKinds.contains($0) }) { kind in
                        NavigationLink {
                            LoopAlertLoopPhoneKindView(kind: kind)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(kind.name)
                                Text(LoopAlertFormat.deliverySummary(state.loopPhoneLevels(kind), off: LoopAlertText.levelOff))
                                    .font(.footnote)
                                    .foregroundColor(.secondary)
                            }
                            .padding(.vertical, 1)
                        }
                    }
                    LoopAlertRemoteNote(part: .loopPhone, isWaiting: !store.remoteOverlay.delivery.isEmpty)
                } header: {
                    Text(LoopAlertText.alertsSection)
                } footer: {
                    Text(String(format: LoopAlertText.loopPhoneAlertsFooter, name))
                }

                if nightBase != nil {
                    Section {
                        DatePicker(LoopAlertText.nightFrom, selection: nightBinding(\.start), displayedComponents: .hourAndMinute)
                        DatePicker(LoopAlertText.nightTo, selection: nightBinding(\.end), displayedComponents: .hourAndMinute)
                        Button {
                            let sent = night
                            Task {
                                if await store.setLoopPhoneNight(sent) { nightBase = sent }
                            }
                        } label: {
                            HStack {
                                Text(LoopAlertText.saveInLoop)
                                if store.isSendingRemote { Spacer(); ProgressView() }
                            }
                        }
                        .disabled(store.isSendingRemote || night == nightBase)
                        if store.remoteOverlay.night != nil {
                            Text(LoopAlertText.remoteSent).font(.footnote).foregroundColor(.secondary)
                        }
                    } header: {
                        Text(LoopAlertText.night)
                    } footer: {
                        Text(String(format: LoopAlertText.loopPhoneNightFooter, name))
                    }
                }
            } else {
                Text(LoopAlertText.loopPhoneNeedsUpdate).foregroundColor(.secondary)
            }
        }
        .navigationTitle(String(format: LoopAlertText.alertsOnLoopPhone, name))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { takeNight() }
        .onChange(of: state?.loopPhoneNight) { takeNight() }
    }

    /// Loop's night window into the pickers, unless there is an unsaved change in them.
    private func takeNight() {
        guard night == nightBase || nightBase == nil, let current = state?.loopPhoneNight else { return }
        night = current
        nightBase = current
    }

    private func nightBinding(_ keyPath: WritableKeyPath<LoopAlertNight, Int>) -> Binding<Date> {
        Binding(
            get: {
                let minutes = night[keyPath: keyPath]
                return Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: Date()) ?? Date()
            },
            set: { date in
                let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                night[keyPath: keyPath] = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
            }
        )
    }
}

/// One kind on the Loop phone: its level by day and at night. A tap sends the choice to Loop.
struct LoopAlertLoopPhoneKindView: View {
    let kind: LoopAlertKind

    @ObservedObject private var store = LoopAlertStore.shared

    private var state: LoopAlertState? { store.shownState }
    private var name: String { LoopAlertFormat.loopPhoneName(state) }
    private var delivery: LoopAlertDelivery { state?.loopPhoneLevels(kind) ?? .loopPhoneDefault(kind) }
    private var night: LoopAlertNight { state?.loopPhoneNight ?? .default }

    var body: some View {
        Form {
            if state?.acceptsRemote(.loopPhone) == true {
                levelSection(String(format: LoopAlertText.dayWindow, "\(LoopAlertFormat.clock(night.end))–\(LoopAlertFormat.clock(night.start))"), \.day, header: String(format: LoopAlertText.onLoopPhone, name))
                levelSection(String(format: LoopAlertText.nightWindow, "\(LoopAlertFormat.clock(night.start))–\(LoopAlertFormat.clock(night.end))"), \.night, footer: String(format: LoopAlertText.loopPhoneLevelsFooter, name))
                if store.remoteProblem?.part == .loopPhone || store.remoteOverlay.delivery[kind] != nil {
                    Section {
                        LoopAlertRemoteNote(part: .loopPhone, isWaiting: store.remoteOverlay.delivery[kind] != nil)
                    }
                }
            } else {
                Text(LoopAlertText.loopPhoneNeedsUpdate).foregroundColor(.secondary)
            }
        }
        .navigationTitle(kind.name)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func levelSection(_ title: String, _ keyPath: WritableKeyPath<LoopAlertDelivery, LoopAlertLevel>, header: String? = nil, footer: String? = nil) -> some View {
        Section {
            ForEach(LoopAlertLevel.allCases) { level in
                Button {
                    // Loop takes day and night together: the other half goes as it is shown here.
                    var value = delivery
                    guard value[keyPath: keyPath] != level else { return }
                    value[keyPath: keyPath] = level
                    Task { await store.setLoopPhoneDelivery(value, for: kind) }
                } label: {
                    HStack(alignment: .center, spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(level.name).foregroundColor(.primary)
                            Text(level == .off ? LoopAlertText.levelOffInfoThere : level.info)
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
                .disabled(store.isSendingRemote)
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
}
