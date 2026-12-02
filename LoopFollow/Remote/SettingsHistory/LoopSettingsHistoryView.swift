// LoopFollow
// LoopSettingsHistoryView.swift

import SwiftUI

/// «Endringshistorikk»: every change to Loop's therapy settings, newest first, wherever it was made.
struct LoopSettingsHistoryView: View {
    @ObservedObject private var store = LoopSettingsHistoryStore.shared
    @State private var isRefreshing = false

    private var mmol: Bool { LoopAlertFormat.isMmol }

    var body: some View {
        List {
            if let history = store.history {
                if history.entries.isEmpty {
                    Section {
                        Text(SettingsHistoryText.empty)
                            .foregroundColor(.secondary)
                    }
                } else {
                    Section {
                        ForEach(history.entries) { entry in
                            NavigationLink {
                                LoopSettingsHistoryDetailView(entryID: entry.id)
                            } label: {
                                LoopSettingsHistoryRow(entry: entry, history: history, mmol: mmol)
                            }
                        }
                    } footer: {
                        Text(SettingsHistoryText.listFooter)
                    }
                }
            } else if store.documentMissing {
                Section {
                    Text(SettingsHistoryText.missing)
                        .foregroundColor(.secondary)
                }
            } else {
                Section {
                    HStack {
                        ProgressView()
                        Text(SettingsHistoryText.loading).foregroundColor(.secondary)
                    }
                }
            }
        }
        .navigationTitle(SettingsHistoryText.title)
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await store.refresh() }
        .task { await store.refresh() }
    }
}

/// One change in the list: when, where from, which set, and the first lines.
struct LoopSettingsHistoryRow: View {
    let entry: LoopSettingsHistoryEntry
    let history: LoopSettingsHistory
    let mmol: Bool

    var body: some View {
        let lines = LoopSettingsChangeFormatter.lines(for: entry, mmol: mmol)
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline) {
                Text(SettingsHistoryText.source(entry, history: history))
                    .font(.subheadline.weight(.semibold))
                Spacer(minLength: 8)
                Text(LoopAlertFormat.when(entry.date))
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            if let set = SettingsHistoryText.setLabel(entry) {
                Text(set)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            ForEach(Array(lines.prefix(3).enumerated()), id: \.offset) { _, line in
                Text(line)
                    .font(.footnote.monospacedDigit())
                    .fixedSize(horizontal: false, vertical: true)
            }
            if lines.count > 3 {
                Text(String(format: SettingsHistoryText.moreLines, lines.count - 3))
                    .font(.footnote)
                    .foregroundColor(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}

/// One change: all its lines, and undo / go back here, each confirmed with exactly what is sent.
struct LoopSettingsHistoryDetailView: View {
    let entryID: String

    @ObservedObject private var store = LoopSettingsHistoryStore.shared
    @State private var pending: LoopSettingsRevert?
    @State private var isSending = false
    @State private var resultTitle = ""
    @State private var resultMessage = ""
    @State private var showResult = false

    private var mmol: Bool { LoopAlertFormat.isMmol }

    var body: some View {
        Group {
            if let history = store.history, let entry = history.entry(entryID) {
                content(entry, history: history)
            } else {
                Text(SettingsHistoryText.entryGone)
                    .foregroundColor(.secondary)
                    .padding()
            }
        }
        .navigationTitle(SettingsHistoryText.detailTitle)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: Binding(get: { pending.map(PendingRevert.init) }, set: { pending = $0?.revert })) { item in
            LoopSettingsRevertConfirmation(
                revert: item.revert,
                mmol: mmol,
                onSend: {
                    let revert = item.revert
                    pending = nil
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { authenticateAndSend(revert) }
                },
                onCancel: { pending = nil }
            )
        }
        .alert(resultTitle, isPresented: $showResult) {
            Button(String(localized: "OK"), role: .cancel) {}
        } message: {
            Text(resultMessage)
        }
    }

    private func content(_ entry: LoopSettingsHistoryEntry, history: LoopSettingsHistory) -> some View {
        let lines = LoopSettingsChangeFormatter.lines(for: entry, mmol: mmol)
        return List {
            Section {
                LabeledContent(SettingsHistoryText.whenLabel, value: DateFormatter.localizedString(from: entry.date, dateStyle: .medium, timeStyle: .short))
                LabeledContent(SettingsHistoryText.sourceLabel, value: SettingsHistoryText.source(entry, history: history))
                if let by = entry.by, !by.isEmpty {
                    LabeledContent(SettingsHistoryText.byLabel, value: by)
                }
                LabeledContent(SettingsHistoryText.setLabelTitle, value: SettingsHistoryText.setLabel(entry) ?? SettingsHistoryText.inUse)
                if let revertOf = entry.revertOf, let original = history.entry(revertOf) {
                    LabeledContent(SettingsHistoryText.revertOfLabel, value: LoopAlertFormat.when(original.date))
                }
            }

            Section(SettingsHistoryText.changesHeader) {
                if lines.isEmpty {
                    Text(SettingsHistoryText.noVisibleChange).foregroundColor(.secondary)
                }
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    Text(line)
                        .font(.callout.monospacedDigit())
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if entry.revertable {
                Section {
                    Button {
                        prepare(.undo, entry: entry, history: history)
                    } label: {
                        Label(SettingsHistoryText.undo, systemImage: "arrow.uturn.backward")
                    }
                    .disabled(isSending)
                    if entry.canGoBack {
                        Button {
                            prepare(.goBack, entry: entry, history: history)
                        } label: {
                            Label(SettingsHistoryText.goBack, systemImage: "clock.arrow.circlepath")
                        }
                        .disabled(isSending)
                    }
                    if isSending {
                        HStack {
                            ProgressView()
                            Text(SettingsHistoryText.sending).foregroundColor(.secondary)
                        }
                    }
                } footer: {
                    Text(entry.canGoBack ? SettingsHistoryText.actionsFooter : SettingsHistoryText.actionsFooterDaySet)
                }
            } else {
                Section {
                    Text(SettingsHistoryText.notRevertable)
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
            }
        }
    }

    private func prepare(_ action: LoopSettingsRevert.Action, entry: LoopSettingsHistoryEntry, history: LoopSettingsHistory) {
        guard let revert = history.revert(action, entry: entry) else {
            show(String(localized: "Error"), SettingsHistoryText.cannotRevertDaySet)
            return
        }
        guard !revert.isEmpty else {
            show(SettingsHistoryText.nothingTitle, SettingsHistoryText.nothingToChange)
            return
        }
        pending = revert
    }

    private func show(_ title: String, _ message: String) {
        resultTitle = title
        resultMessage = message
        showResult = true
    }

    private func authenticateAndSend(_ revert: LoopSettingsRevert) {
        AuthService.authenticate(reason: String(localized: "Confirm your identity to change Loop's settings.")) { result in
            DispatchQueue.main.async {
                switch result {
                case .success:
                    send(revert)
                case let .unavailable(message):
                    show(String(localized: "Error"), message)
                case .failed:
                    show(String(localized: "Error"), String(localized: "Authentication failed"))
                case .canceled:
                    break
                }
            }
        }
    }

    private func send(_ revert: LoopSettingsRevert) {
        let qrCodeURL = Storage.shared.loopAPNSQrCodeURL.value
        guard !TOTPService.shared.isTOTPBlocked(qrCodeURL: qrCodeURL) else {
            show(String(localized: "Error"), String(localized: "This OTP code has already been used for a command. Wait for the next code before sending."))
            return
        }
        guard let otpCode = TOTPGenerator.extractOTPFromURL(qrCodeURL) else {
            show(String(localized: "Error"), String(localized: "Invalid QR code URL. Please re-scan the QR code in settings."))
            return
        }
        let dayProfiles = LoopInsightStore.shared.document?.insight.dayProfiles
        if revert.daySet != nil {
            // An older Loop ignores `day-set` and would change the set in use instead.
            guard dayProfiles?.canEditSets == true else {
                show(String(localized: "Error"), String(localized: "This Loop can't take changes to one set yet. Update Loop first.", comment: "Day set editor: Loop doesn't know day-set"))
                return
            }
        }
        let payload = revert.payload(
            activeDaySet: store.history?.daySets?.active ?? dayProfiles?.active,
            dayStartHour: dayProfiles?.dayStartHour ?? 6,
            dayEndHour: dayProfiles?.dayEndHour ?? 17
        )
        guard !payload.isEmpty else {
            show(SettingsHistoryText.nothingTitle, SettingsHistoryText.nothingToChange)
            return
        }
        isSending = true
        LoopAPNSService().sendTherapySettingsViaAPNS(therapySettings: payload, otp: otpCode) { success, errorMessage in
            DispatchQueue.main.async {
                isSending = false
                if success {
                    TOTPService.shared.markTOTPAsUsed(qrCodeURL: qrCodeURL)
                    TaskScheduler.shared.rescheduleTask(id: .profile, to: Date().addingTimeInterval(20))
                    LogManager.shared.log(category: .apns, message: "Settings history: revert of \(revert.entryID) sent (\(revert.keys.map(\.rawValue).joined(separator: ", ")))")
                    show(String(localized: "Sent"), String(localized: "Loop confirms with a notification when the new settings are saved. If a value is outside what Loop allows, nothing is changed."))
                    // Loop records the change as a new entry and shares it within a minute or two.
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 90 * 1_000_000_000)
                        await store.refresh()
                    }
                } else {
                    LogManager.shared.log(category: .apns, message: "Settings history: revert failed: \(errorMessage ?? "unknown error")")
                    show(String(localized: "Error"), errorMessage ?? String(localized: "Failed to send the settings. Check your Loop APNS configuration."))
                }
            }
        }
    }

    private struct PendingRevert: Identifiable {
        let revert: LoopSettingsRevert
        var id: String { "\(revert.entryID)-\(revert.action == .undo ? "undo" : "back")" }
    }
}

/// Before anything is sent: exactly which values go to Loop, from what they are now.
private struct LoopSettingsRevertConfirmation: View {
    let revert: LoopSettingsRevert
    let mmol: Bool
    let onSend: () -> Void
    let onCancel: () -> Void

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(revert.action == .undo ? SettingsHistoryText.confirmUndoIntro : SettingsHistoryText.confirmGoBackIntro)
                        .font(.subheadline)
                    if let daySet = revert.daySet {
                        Label(String(format: SettingsHistoryText.confirmDaySet, LoopInsightDayProfiles.name(daySet)), systemImage: "calendar")
                            .font(.subheadline.weight(.semibold))
                    }
                }
                Section(SettingsHistoryText.willBeSent) {
                    ForEach(Array(LoopSettingsChangeFormatter.lines(for: revert, mmol: mmol).enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.callout.monospacedDigit())
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                if !revert.unsendable.isEmpty {
                    Section {
                        Text(String(format: SettingsHistoryText.unsendable, revert.unsendable.map(LoopSettingsChangeFormatter.name).joined(separator: ", ")))
                            .font(.footnote)
                            .foregroundColor(.orange)
                    }
                }
                Section {
                    Button(role: .destructive, action: onSend) {
                        Text(String(localized: "Send to Loop"))
                            .fontWeight(.semibold)
                            .frame(maxWidth: .infinity)
                    }
                } footer: {
                    Text(SettingsHistoryText.confirmFooter)
                }
            }
            .navigationTitle(revert.action == .undo ? SettingsHistoryText.undo : SettingsHistoryText.goBack)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "Cancel"), action: onCancel)
                }
            }
        }
    }
}

/// The texts of the settings history (table SettingsHistory).
enum SettingsHistoryText {
    static var title: String { String(localized: "Change History", table: "SettingsHistory", comment: "Screen title: history of therapy settings changes") }
    static var detailTitle: String { String(localized: "Change", table: "SettingsHistory", comment: "Screen title: one change") }
    static var empty: String { String(localized: "No changes yet. Loop lists every change to the therapy settings here from now on.", table: "SettingsHistory", comment: "Empty history") }
    static var missing: String { String(localized: "Loop has no change history in Nightscout yet. It needs a newer Loop build.", table: "SettingsHistory", comment: "No history document") }
    static var loading: String { String(localized: "Reading Nightscout …", table: "SettingsHistory", comment: "Loading") }
    static var listFooter: String { String(localized: "Changes made in Loop and from LoopFollow, newest first. Loop keeps the last 60 changes, at most 90 days.", table: "SettingsHistory", comment: "Under the list") }
    static var moreLines: String { String(localized: "and %d more", table: "SettingsHistory", comment: "Row: more change lines than shown (1: count)") }
    static var entryGone: String { String(localized: "This change is no longer in Loop's history.", table: "SettingsHistory", comment: "Detail: entry gone") }
    static var whenLabel: String { String(localized: "When", table: "SettingsHistory", comment: "Detail label") }
    static var sourceLabel: String { String(localized: "Made", table: "SettingsHistory", comment: "Detail label: where the change was made") }
    static var byLabel: String { String(localized: "By", table: "SettingsHistory", comment: "Detail label: who") }
    static var setLabelTitle: String { String(localized: "Settings", table: "SettingsHistory", comment: "Detail label: which set of settings") }
    static var revertOfLabel: String { String(localized: "Reverts the change of", table: "SettingsHistory", comment: "Detail label: the change this one reverted (value: its time)") }
    static var inUse: String { String(localized: "The settings in use", table: "SettingsHistory", comment: "Which set: Loop's settings in use") }
    static var changesHeader: String { String(localized: "Changes", table: "SettingsHistory", comment: "Section header") }
    static var noVisibleChange: String { String(localized: "No difference to show.", table: "SettingsHistory", comment: "Entry without visible lines") }
    static var undo: String { String(localized: "Undo This Change", table: "SettingsHistory", comment: "Button: send the values before this change") }
    static var goBack: String { String(localized: "Go Back to Here", table: "SettingsHistory", comment: "Button: all settings as right after this change") }
    static var sending: String { String(localized: "Sending …", table: "SettingsHistory", comment: "Sending a revert") }
    static var actionsFooter: String { String(localized: "Undo puts back what this change replaced. Go back to here sets every setting as it was right after this change, also undoing later changes.", table: "SettingsHistory", comment: "Under the two buttons") }
    static var actionsFooterDaySet: String { String(localized: "Undo puts back what this change replaced in that set.", table: "SettingsHistory", comment: "Under the undo button for a day set change") }
    static var notRevertable: String { String(localized: "Loop changing to the other set at 17:00 can't be undone here. Choose the set in Insight instead.", table: "SettingsHistory", comment: "Day switch entries") }
    static var cannotRevertDaySet: String { String(localized: "Loop doesn't share that set any more (the two sets are off), so it can't be changed from here.", table: "SettingsHistory", comment: "Undo of a day set change without the sets") }
    static var nothingTitle: String { String(localized: "Nothing to Change", table: "SettingsHistory", comment: "Alert title") }
    static var nothingToChange: String { String(localized: "The settings are already like that.", table: "SettingsHistory", comment: "Revert: nothing differs") }
    static var confirmUndoIntro: String { String(localized: "These values go back to what they were before the change:", table: "SettingsHistory", comment: "Confirmation intro: undo") }
    static var confirmGoBackIntro: String { String(localized: "These settings go back to how they were right after the change:", table: "SettingsHistory", comment: "Confirmation intro: go back") }
    static var confirmDaySet: String { String(localized: "For %@", table: "SettingsHistory", comment: "Confirmation: the day set it goes to (1: set name)") }
    static var willBeSent: String { String(localized: "Sent to Loop", table: "SettingsHistory", comment: "Confirmation section: what is sent (now → then)") }
    static var unsendable: String { String(localized: "Not sent, because Loop's history has no earlier value: %@", table: "SettingsHistory", comment: "Confirmation: keys without a value (1: names)") }
    static var confirmFooter: String { String(localized: "Sent as an ordinary settings change, which Loop checks like any other. Loop lists it here as a new change.", table: "SettingsHistory", comment: "Confirmation footer") }
    static var linkSubtitle: String { String(localized: "Every change, undo or go back", table: "SettingsHistory", comment: "Remote hub row subtitle") }

    static func source(_ entry: LoopSettingsHistoryEntry, history: LoopSettingsHistory) -> String {
        switch entry.source {
        case .loop: return String(localized: "In Loop", table: "SettingsHistory", comment: "Source: changed in Loop's settings")
        case .loopFollow: return String(localized: "From LoopFollow", table: "SettingsHistory", comment: "Source: a therapy settings command from LoopFollow")
        case .insight: return String(localized: "Insight suggestion", table: "SettingsHistory", comment: "Source: an insight suggestion turned on")
        case .revert: return String(localized: "Revert", table: "SettingsHistory", comment: "Source: undone or gone back from the history")
        case .daySwitch:
            switch history.switchedTo(entry) {
            case "kindergarten": return String(localized: "Changed to the kindergarten set", table: "SettingsHistory", comment: "Source: Loop changed to the kindergarten set")
            case "home": return String(localized: "Changed to the home set", table: "SettingsHistory", comment: "Source: Loop changed to the home set")
            default: return String(localized: "Changed set", table: "SettingsHistory", comment: "Source: Loop changed day set (which one unknown)")
            }
        case .unknown: return String(localized: "Changed", table: "SettingsHistory", comment: "Source unknown")
        }
    }

    /// For a change to the set not in use: which set. Nil for the settings in use.
    static func setLabel(_ entry: LoopSettingsHistoryEntry) -> String? {
        guard let daySet = entry.daySet else { return nil }
        return String(format: String(localized: "%@ (not in use then)", table: "SettingsHistory", comment: "Which set: a day set not in use at the time (1: set name)"), LoopInsightDayProfiles.name(daySet))
    }
}
