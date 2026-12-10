// LoopFollow
// EveningWatchRemoteSettingsView.swift

import SwiftUI

/// Loop's high watch settings, changed from LoopFollow: the same rows, ranges and steps as Loop's
/// own screen (`EveningWatchSettingsList` in Loop), in the same order. It works on a draft; «Lagre
/// i Loop» sends what was changed in one message, and Loop uses it after its next run. Only with a
/// Loop that says it takes them (`remote: 2` in its profile).
struct EveningWatchRemoteSettingsView: View {
    typealias Draft = EveningWatch.RemoteDraft

    @ObservedObject private var loopSettings = Storage.shared.eveningWatchLoopSettings
    @ObservedObject private var remote = EveningWatchRemoteStore.shared
    @State private var draft: Draft
    /// What Loop has (with what was sent from here laid over it): the draft is compared to it.
    @State private var base: Draft?
    @State private var confirmsAutomatic = false

    init() {
        let settings = EveningWatchRemoteStore.shared.shown(Storage.shared.eveningWatchLoopSettings.value)
        let current = settings.flatMap { $0.canChangeFromHere ? Draft($0) : nil }
        _draft = State(initialValue: current ?? Draft())
        _base = State(initialValue: current)
    }

    /// Loop's settings as shown: the profile's, with what was sent and hasn't come back yet.
    private var shown: EveningWatch.LoopSettings? { remote.shown(loopSettings.value) }

    private var hasChanges: Bool { base.map { draft.hasChanges(from: $0) } ?? false }

    var body: some View {
        Form {
            if let shown, shown.canChangeFromHere {
                // The draft is filled when the screen is made, or when Loop's settings first come.
                if base != nil {
                    modeSection
                    aiSection
                    whenSection
                    glucoseSection
                    doseSection(shown)
                    saveSection
                    Section {
                        NavigationLink(String(localized: "What it has done", table: "EveningWatch", comment: "Opens the evening watch's log")) {
                            EveningWatchLogView()
                        }
                    }
                }
            } else if shown == nil {
                Text(EveningWatchText.notUploaded).foregroundColor(.secondary)
            } else {
                Text(EveningWatchText.updateLoopToChange).foregroundColor(.secondary)
            }
        }
        .navigationTitle(Text(verbatim: EveningWatchText.symbol + " " + EveningWatchText.name))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { take(shown) }
        .onChange(of: shown) { take(shown) }
        // An alert, not a confirmation dialog: on iOS 26 a dialog over a form lets taps through.
        .alert(EveningWatchText.confirmAutomaticTitle, isPresented: $confirmsAutomatic) {
            Button(EveningWatchText.saveInLoop) { save() }
            Button(EveningWatchText.cancel, role: .cancel) {}
        } message: {
            Text(EveningWatchText.confirmAutomatic(draft))
        }
    }

    // MARK: Sections, in Loop's order

    private var modeSection: some View {
        Section {
            Picker(selection: $draft.mode) {
                Text(String(localized: "Off", table: "EveningWatch", comment: "Evening watch mode in Loop")).tag(EveningWatch.LoopSettings.Mode.off)
                Text(EveningWatchText.modeSuggest).tag(EveningWatch.LoopSettings.Mode.suggest)
                Text(String(localized: "Automatic", table: "EveningWatch", comment: "An evening watch dose given by itself")).tag(EveningWatch.LoopSettings.Mode.automatic)
            } label: {
                EmptyView()
            }
            .pickerStyle(.segmented)
        } footer: {
            Text(EveningWatchText.modeFooter(draft))
        }
    }

    private var aiSection: some View {
        Section {
            Toggle(isOn: $draft.followsAI) {
                Label {
                    Text(String(localized: "Use the AI's assessment", table: "EveningWatch", comment: "High watch setting: follow the insight AI's assessment"))
                } icon: {
                    Image(systemName: "sparkles")
                }
            }
        } footer: {
            Text(EveningWatchText.followsAIFooter)
        }
    }

    private var whenSection: some View {
        Section {
            Toggle(String(localized: "Around the clock", table: "EveningWatch", comment: "High watch setting: it watches all day and night"), isOn: $draft.allDay)
            if !draft.allDay || draft.mode == .automatic {
                timeRow(draft.allDay ? EveningWatchText.givesItselfFrom : EveningWatchText.from, \.start)
                timeRow(EveningWatchText.to, \.end)
            }
            timeRow(String(localized: "Late from", table: "EveningWatch", comment: "Evening watch setting"), \.lateFrom)
        } header: {
            Text(String(localized: "When", table: "EveningWatch", comment: "High watch setting: when it watches"))
        } footer: {
            VStack(alignment: .leading, spacing: 8) {
                if draft.allDay {
                    Text(EveningWatchText.allDayFooter)
                }
                Text(EveningWatchText.lateFooter)
            }
        }
    }

    private var glucoseSection: some View {
        Section {
            Stepper(value: stepped(\.risingFrom, Draft.glucoseStep), in: Draft.risingRange, step: Draft.glucoseStep) {
                valueRow(EveningWatchText.risingFrom, EveningWatchText.glucoseWithUnit(draft.risingFrom))
            }
            Stepper(value: stepped(\.highFrom, Draft.glucoseStep), in: Draft.highRange, step: Draft.glucoseStep) {
                valueRow(EveningWatchText.highFrom, EveningWatchText.glucoseWithUnit(draft.highFrom))
            }
        } header: {
            Text(EveningWatchText.glucoseHeader)
        } footer: {
            Text(EveningWatchText.glucoseFooter)
        }
    }

    private func doseSection(_ shown: EveningWatch.LoopSettings) -> some View {
        Section {
            Stepper(value: stepped(\.startUnits, Draft.startUnitsStep), in: Draft.startUnitsRange, step: Draft.startUnitsStep) {
                valueRow(EveningWatchText.doseAt12, EveningWatchText.unitsWithUnit(draft.startUnits))
            }
            if let learned = shown.learnedUnits {
                HStack {
                    valueRow(EveningWatchText.learned, EveningWatchText.unitsWithUnit(learned))
                    Button(EveningWatchText.reset) {
                        Task { await remote.resetLearnedDose() }
                    }
                    .buttonStyle(.borderless)
                    .disabled(remote.isSending)
                }
            }
            Stepper(value: stepped(\.maximumIOB, Draft.maximumIOBStep), in: Draft.maximumIOBRange, step: Draft.maximumIOBStep) {
                valueRow(String(localized: "Insulin on board under", table: "EveningWatch", comment: "Evening watch setting"), EveningWatchText.unitsWithUnit(draft.maximumIOB))
            }
            Stepper(value: stepped(\.maximumPerEvening, Draft.maximumPerEveningStep), in: Draft.maximumPerEveningRange, step: Draft.maximumPerEveningStep) {
                valueRow(
                    draft.allDay
                        ? String(localized: "At most per 6 hours", table: "EveningWatch", comment: "High watch setting around the clock")
                        : String(localized: "At most per evening", table: "EveningWatch", comment: "Evening watch setting"),
                    EveningWatchText.unitsWithUnit(draft.maximumPerEvening)
                )
            }
            Stepper(value: $draft.dosesPerEvening, in: Draft.dosesPerEveningRange) {
                valueRow(draft.allDay ? EveningWatchText.dosesPer6Hours : EveningWatchText.dosesPerEvening, "\(draft.dosesPerEvening)")
            }
            Stepper(value: $draft.minutesBetween, in: Draft.minutesBetweenRange, step: Draft.minutesBetweenStep) {
                valueRow(EveningWatchText.atLeastBetween, EveningWatchText.minutes(draft.minutesBetween))
            }
        } header: {
            Text(EveningWatchText.doseHeader)
        } footer: {
            Text(EveningWatchText.doseFooter)
        }
    }

    private var saveSection: some View {
        Section {
            Button {
                // Automatic gives insulin by itself: say what that means before it is sent.
                if draft.mode == .automatic, base?.mode != .automatic {
                    confirmsAutomatic = true
                } else {
                    save()
                }
            } label: {
                HStack {
                    Text(EveningWatchText.saveInLoop)
                    if remote.isSending { Spacer(); ProgressView() }
                }
            }
            .disabled(remote.isSending || !hasChanges)
            if let problem = remote.problem {
                Label(problem, systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundColor(.orange)
            } else if remote.isWaitingForLoop {
                Text(EveningWatchText.sent)
                    .font(.footnote)
                    .foregroundColor(.secondary)
            }
        } footer: {
            Text(EveningWatchText.saveFooter)
        }
    }

    // MARK: Draft

    private func save() {
        guard let base else { return }
        let sent = draft
        Task {
            // Sent: what was sent is now what the draft is compared to, also before Loop answers.
            if await remote.send(sent, base: base) { self.base = sent }
        }
    }

    /// Loop's settings into the draft. What the user has changed and not saved stays; the rest follows Loop.
    private func take(_ settings: EveningWatch.LoopSettings?) {
        guard let settings, settings.canChangeFromHere else { return }
        let current = Draft(settings)
        if let base {
            guard current != base else { return }
            draft = draft.rebased(from: base, to: current)
        } else {
            draft = current
        }
        base = current
    }

    // MARK: Rows

    private func timeRow(_ title: String, _ keyPath: WritableKeyPath<Draft, Int>) -> some View {
        DatePicker(title, selection: Binding(
            get: {
                let minutes = draft[keyPath: keyPath]
                return Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: Date()) ?? Date()
            },
            set: { date in
                let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                draft[keyPath: keyPath] = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
            }
        ), displayedComponents: .hourAndMinute)
    }

    /// A decimal setting kept on its step, so repeated taps don't drift (0.15000000000000002).
    private func stepped(_ keyPath: WritableKeyPath<Draft, Double>, _ step: Double) -> Binding<Double> {
        Binding(
            get: { draft[keyPath: keyPath] },
            set: { draft[keyPath: keyPath] = (($0 / step).rounded() * step * 100).rounded() / 100 }
        )
    }

    private func valueRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value).foregroundColor(.secondary)
        }
    }
}
