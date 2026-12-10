// LoopFollow
// LoopInsightView.swift

// The insight tab, laid out like Loop's own: the situation now, today, this week and suggested
// settings, short; the rest behind «Vis detaljer» — as Loop last put it in Nightscout.

import SwiftUI

struct LoopInsightView: View {
    @ObservedObject var store: LoopInsightStore = .shared
    /// The newest reading, as on Home, so the insight shows the same number (Julia, 7 December 2026).
    @ObservedObject var latestBG = Observable.shared.bg
    @ObservedObject var latestBGTime = Storage.shared.lastBgReadingTimeSeconds
    /// False when shown inside the menu's navigation stack.
    var embedsInNavigationStack = true

    private var status: LoopInsightStatus? { store.document?.insight }

    var body: some View {
        if embedsInNavigationStack {
            NavigationStack { content }
        } else {
            content
        }
    }

    @State private var showsDetails = false
    /// What has been sent to Loop and not yet come back in its insight, by a key per item.
    @State private var sent: Set<String> = []
    @State private var sendProblem: String?
    @State private var complaint: LoopInsightComplaint?
    @State private var newNote = ""
    @FocusState private var noteFocused: Bool
    /// Facts written here and sent to Loop, as JSON: shown at once, until Loop's own list has them.
    @AppStorage("loopInsightPendingNotes") private var pendingNotesJSON = "[]"
    /// The day set being edited.
    @State var editingSet: DaySetTarget?
    @State var confirmsOneSet = false
    /// When «Activate» or «Undo» was sent for a suggestion, by "activate-<id>" or "undo-<id>".
    @State var activationSent: [String: Date] = [:]
    /// Held back or rejected here, by topic, until Loop's board says the same (nil: shown again).
    @State var localDecisions: [String: InsightBoard.Decision?] = [:]
    /// When a new review of the settings was asked for from here (seconds since 1970; 0: not asked).
    /// Kept, so the screen still says what happened to it after being closed and opened.
    @AppStorage("loopInsightReviewAskedAt") private var reviewAskedAtSeconds: Double = 0

    private var reviewAskedAt: Date? {
        reviewAskedAtSeconds > 0 ? Date(timeIntervalSince1970: reviewAskedAtSeconds) : nil
    }

    static var cannotSendText: String {
        Storage.shared.nsWriteAuth.value
            ? String(localized: "Couldn't send it to Loop: Nightscout didn't take it. Try again.", table: "LoopInsight", comment: "Insight: sending feedback to Nightscout failed")
            : String(localized: "LoopFollow can only read Nightscout, so it can't send this to Loop. Give LoopFollow a token with the careportal role (Settings → Nightscout).", table: "LoopInsight", comment: "Insight: feedback could not be sent, the Nightscout token can't write")
    }

    /// Reads Loop's insight again when Loop has had time to act on what was sent: it reads its
    /// inbox after a loop, at most every two minutes.
    private func refreshAfterSending(_ delays: [Int] = [150, 330]) async {
        for delay in delays {
            try? await Task.sleep(nanoseconds: UInt64(delay) * 1_000_000_000)
            await store.refresh(force: true)
        }
    }

    // MARK: Facts on their way to Loop

    struct PendingNote: Codable, Equatable, Identifiable {
        var text: String
        var date: Date
        var id: String { text }
    }

    static func pendingNotes(_ json: String, known: [String], now: Date = Date()) -> [PendingNote] {
        let all = (try? JSONDecoder().decode([PendingNote].self, from: Data(json.utf8))) ?? []
        // Gone once Loop's list has it; after a day Loop is not going to take it.
        return all.filter { note in !known.contains(note.text) && now.timeIntervalSince(note.date) < 24 * 3600 }
    }

    private func setPendingNotes(_ notes: [PendingNote]) {
        pendingNotesJSON = (try? JSONEncoder().encode(notes)).map { String(decoding: $0, as: UTF8.self) } ?? "[]"
    }

    private func sendNote() {
        let text = newNote.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let known = status?.profile?.notes.map(\.text) ?? []
        newNote = ""
        noteFocused = false
        guard !known.contains(text) else { return }
        var pending = Self.pendingNotes(pendingNotesJSON, known: known).filter { $0.text != text }
        pending.append(PendingNote(text: text, date: Date()))
        setPendingNotes(pending)
        Task {
            if await LoopInsightFeedbackSender.send(action: "note", text: text) {
                sendProblem = nil
                await refreshAfterSending()
            } else {
                // Not sent: back in the field, so it is not lost and can be sent again.
                setPendingNotes(Self.pendingNotes(pendingNotesJSON, known: known).filter { $0.text != text })
                if newNote.isEmpty { newNote = text }
                sendProblem = Self.cannotSendText
            }
        }
    }

    private func askForReview() {
        Task {
            if await LoopInsightFeedbackSender.send(action: "review") {
                reviewAskedAtSeconds = Date().timeIntervalSince1970
                sendProblem = nil
                // Loop takes it within five minutes; the answer usually within a quarter of an hour.
                await refreshAfterSending([150, 330, 600, 900, 1500])
            } else {
                sendProblem = Self.cannotSendText
            }
        }
    }
    /// The conversation with the AI, kept on this phone (since 6 December 2026).
    @StateObject var chat = InsightChatModel(storageKey: "loopInsightChatMessages") { system, turns in
        try await LoopInsightChatClient.ask(system: system, turns: turns)
    }

    /// Today's text and numbers, only while they are from today.
    private var todayText: LoopInsightText? {
        status?.todayText.flatMap { Calendar.current.isDateInToday($0.createdAt) ? $0 : nil }
    }

    private var today: LoopInsightToday? {
        status?.today.flatMap { Calendar.current.isDateInToday($0.computedAt) ? $0 : nil }
    }

    private var content: some View {
        List {
            if let status, let board = status.board, board.version <= InsightBoard.currentVersion {
                // A Loop from 3 December 2026 on: the same board as in Loop.
                v3Sections(status, board)
            } else if let status, let analysis = status.analysis {
                // A Loop from 28 November 2026 on: the rebuilt insight.
                v2Sections(status, analysis)
            } else {
                nowSection
                todaySection
                weekSection
                // Loop says which have been carried out since; a setting changed to something else is not suggested.
                if let suggestions = status?.longTermText?.suggestions?.filter({ !$0.isStale }), !suggestions.isEmpty {
                    suggestionsSection(suggestions)
                }
                if hasDetails {
                    detailsSection
                }
            }
            updateSection
        }
        .sheet(item: $complaint) { complaint in
            LoopInsightComplaintSheet { comment in
                send(complaint.key, action: complaint.action, helpful: false, comment: comment, target: complaint.target)
            }
        }
        .sheet(item: $editingSet) { target in
            TherapySettingsView(daySet: target)
        }
        .listStyle(.insetGrouped)
        .scrollDismissesKeyboard(.interactively)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button(String(localized: "Done", table: "LoopInsight", comment: "Insight: closes the keyboard")) {
                    noteFocused = false
                    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                }
            }
        }
        .navigationTitle(String(localized: "Insight", table: "LoopInsight", comment: "Title of the insight tab"))
        .navigationBarTitleDisplayMode(.inline)
        .refreshable {
            await store.requestFreshLook()
        }
        .task {
            await store.refresh()
            // Loop updates it at most every half hour; reading every five minutes while open keeps up.
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 300 * 1_000_000_000)
                await store.refresh()
            }
        }
    }

    // MARK: Now

    @ViewBuilder
    private var nowSection: some View {
        Section {
            if let text = todayText, let now = text.now {
                VStack(alignment: .leading, spacing: 10) {
                    Text(now)
                        .font(.body.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    if let action = text.action {
                        Label {
                            Text(action).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                        } icon: {
                            Image(systemName: "hand.point.right.fill").foregroundColor(.orange)
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    Text(text.createdAt.formatted(date: .omitted, time: .shortened))
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
                .padding(.vertical, 4)
            } else if store.document?.aiEnabled == true {
                Text(String(localized: "The AI looks at the situation every half hour from 06:00.", table: "LoopInsight", comment: "Shown before the AI has written about the situation now"))
                    .font(.footnote)
                    .foregroundColor(.secondary)
            } else if store.document == nil {
                Text(String(localized: "Nothing from Loop yet. Loop puts the insight in Nightscout, and it is read from there.", table: "LoopInsight", comment: "Insight tab before anything was read"))
                    .font(.footnote)
                    .foregroundColor(.secondary)
            }
        } header: {
            Text(String(localized: "Now", table: "LoopInsight", comment: "Header of the situation now in the insight tab"))
        }
    }

    // MARK: Today

    @ViewBuilder
    private var todaySection: some View {
        Section {
            if let text = todayText, !text.summary.isEmpty {
                Text(text.summary)
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let text = todayText {
                InsightList(title: String(localized: "Why", table: "LoopInsight", comment: "Insight: heading of the causes of how today is going"), lines: text.causes, symbol: "magnifyingglass", color: .orange)
                InsightList(title: String(localized: "Do This", table: "LoopInsight", comment: "Insight: heading of what to do for more time in range"), lines: text.fixes, symbol: "target", color: .green)
            }
            if let today, let period = today.period {
                PeriodRow(period: period, hoursAboveTen: today.hoursAboveTen)
            } else if store.document != nil, status?.today == nil {
                Text(String(localized: "No numbers yet. Loop reads them from Nightscout.", table: "LoopInsight", comment: "Insight tab: the document has no numbers yet"))
                    .font(.footnote)
                    .foregroundColor(.secondary)
            }
        } header: {
            Text(String(localized: "Today", table: "LoopInsight", comment: "Header of today's section in the insight tab"))
        }
    }

    // MARK: This week

    @ViewBuilder
    private var weekSection: some View {
        Section {
            if let text = status?.longTermText, !text.summary.isEmpty {
                Text(text.summary)
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
                if let trend = text.trend {
                    Label {
                        Text(trend).font(.footnote).fixedSize(horizontal: false, vertical: true)
                    } icon: {
                        Image(systemName: "chart.line.uptrend.xyaxis").foregroundColor(.purple)
                    }
                }
                InsightList(title: String(localized: "For More Time in Range", table: "LoopInsight", comment: "Insight: heading of the week's concrete measures"), lines: text.fixes, symbol: "target", color: .green)
            } else if store.document?.aiEnabled == true {
                Text(String(localized: "The AI looks at the week each night after 04:00.", table: "LoopInsight", comment: "Shown before the AI has written about the week"))
                    .font(.footnote)
                    .foregroundColor(.secondary)
            }
            if let week = status?.longTerm?.last7Days {
                LabeledValue(label: String(localized: "Last 7 days", table: "LoopInsight", comment: "Insight: last seven days"), value: periodSummary(week))
            }
            if let days = status?.longTerm?.recentDays, days.count >= 3 {
                RecentDaysRow(days: days)
            }
            if let weeks = status?.longTerm?.weeks, weeks.count >= 2 {
                LabeledValue(
                    label: String(localized: "Last 4 weeks", table: "LoopInsight", comment: "Insight: time in range week by week"),
                    value: weeks.map { "\($0.period.timeInRangePercent)" }.joined(separator: " → ") + " %"
                )
            }
        } header: {
            Text(String(localized: "This Week", table: "LoopInsight", comment: "Header of the week section in the insight tab"))
        }
    }

    // MARK: Suggested settings

    private func suggestionsSection(_ suggestions: [LoopInsightSuggestion]) -> some View {
        Section {
            ForEach(suggestions, id: \.self) { suggestion in
                SuggestionRow(suggestion: suggestion, action: suggestionAction(suggestion, setName: nil))
            }
        } header: {
            Text(String(localized: "Suggested Settings", table: "LoopInsight", comment: "Header of the suggested therapy settings changes in the insight tab"))
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                Text(String(localized: "Only patterns seen on at least three days. Talk it over with the diabetes team before changing anything.", table: "LoopInsight", comment: "Footer of the suggested therapy settings changes in the insight tab"))
                if let sendProblem {
                    Text(sendProblem).foregroundColor(.orange)
                }
            }
        }
    }

    // MARK: Details

    private var hasDetails: Bool {
        if let todayText, !todayText.doseHints.isEmpty { return true }
        if let today, today.forecastDeviationMmol != nil || !today.meals.isEmpty { return true }
        if let text = status?.longTermText, !text.points.isEmpty || !text.doseHints.isEmpty { return true }
        if let longTerm = status?.longTerm, !longTerm.dayparts.isEmpty || !longTerm.advice.isEmpty { return true }
        return false
    }

    private var detailsSection: some View {
        Section {
            DisclosureGroup(isExpanded: $showsDetails) {
                if let text = todayText {
                    hints(text.doseHints)
                }
                if let today, let deviation = today.forecastDeviationMmol {
                    Label {
                        Text(deviationText(deviation)).font(.subheadline)
                    } icon: {
                        Image(systemName: deviation > 0 ? "arrow.up.right" : deviation < 0 ? "arrow.down.right" : "equal")
                            .foregroundColor(abs(deviation) >= 1 ? .orange : .secondary)
                    }
                }
                if let today {
                    ForEach(today.meals, id: \.date) { meal in
                        MealRow(meal: meal)
                    }
                }
                if let text = status?.longTermText {
                    ForEach(text.points, id: \.self) { point in
                        Text(verbatim: "• \(point)")
                            .font(.footnote)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    hints(text.doseHints)
                }
                if let longTerm = status?.longTerm {
                    ForEach(longTerm.dayparts, id: \.name) { part in
                        DaypartRow(part: part)
                    }
                    if !longTerm.advice.isEmpty {
                        let accepted = longTerm.advice.filter(\.accepted)
                        LabeledValue(
                            label: String(localized: "AI doses shown / used", table: "LoopInsight", comment: "Insight: AI doses shown and used"),
                            value: "\(longTerm.advice.count) / \(accepted.count)"
                        )
                        ForEach(longTerm.advice.suffix(5).reversed(), id: \.date) { record in
                            AdviceRow(record: record)
                        }
                    }
                }
            } label: {
                Text(String(localized: "Show Details", table: "LoopInsight", comment: "Disclosure for the details behind the insight"))
            }
        }
    }

    private func hints(_ hints: [String]) -> some View {
        ForEach(hints, id: \.self) { hint in
            Label {
                Text(hint).font(.footnote).fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "lightbulb").foregroundColor(.purple)
            }
        }
    }

    private func deviationText(_ deviation: Double) -> String {
        if deviation >= 1 || deviation <= -1 {
            let value = mmol(abs(deviation))
            return deviation > 0
                ? String(format: NSLocalizedString("Loop is forecasting %@ mmol/L lower than usual today: more insulin is needed than usual.", tableName: "LoopInsight", comment: "Insight: today's forecast deviation, more insulin needed (1: mmol/L)"), value)
                : String(format: NSLocalizedString("Loop is forecasting %@ mmol/L higher than usual today: less insulin is needed than usual.", tableName: "LoopInsight", comment: "Insight: today's forecast deviation, less insulin needed (1: mmol/L)"), value)
        }
        return String(format: NSLocalizedString("Loop's forecast is about as usual today (%@ mmol/L).", tableName: "LoopInsight", comment: "Insight: today's forecast deviation is small (1: signed mmol/L)"), signed(deviation))
    }

    // MARK: Updating

    private var updateSection: some View {
        Section {
            Button {
                Task { await store.requestFreshLook() }
            } label: {
                HStack {
                    Text(String(localized: "Update Now", table: "LoopInsight", comment: "Button reading the insight from Nightscout again"))
                    Spacer()
                    if store.isLoading {
                        ProgressView()
                    }
                }
            }
            .disabled(store.isLoading)
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                if store.requestedAt != nil {
                    Label {
                        Text(String(localized: "Asked Loop for a fresh look. It answers on its next run, within about 5 minutes.", table: "LoopInsight", comment: "Insight: waiting for Loop after pull to refresh"))
                    } icon: {
                        ProgressView().controlSize(.mini)
                    }
                }
                if let document = store.document {
                    Text(String(format: NSLocalizedString("From Loop %@.", tableName: "LoopInsight", comment: "Insight: when Loop last uploaded it (1: time)"), document.uploadedAt.formatted(date: Calendar.current.isDateInToday(document.uploadedAt) ? .omitted : .abbreviated, time: .shortened)))
                    if let updated = document.insight.dataUpdatedAt {
                        Text(String(format: NSLocalizedString("Numbers from Nightscout %@.", tableName: "LoopInsight", comment: "Insight: when Loop read the numbers (1: time)"), updated.formatted(date: .omitted, time: .shortened)))
                    }
                    if let error = document.insight.lastError {
                        Text(error).foregroundColor(.orange)
                    }
                    if document.aiEnabled {
                        Text(String(format: NSLocalizedString("AI in Loop today: %1$@ calls, about $%2$@ (about %3$@ kr).", tableName: "LoopInsight", comment: "Insight: OpenAI use today in Loop (1: calls)(2: dollars)(3: kroner)"),
                                    "\(document.aiUsageToday.calls)",
                                    document.aiUsageToday.dollars.formatted(.number.precision(.fractionLength(2))),
                                    (document.aiUsageToday.dollars * 10.5).formatted(.number.precision(.fractionLength(0)))))
                    } else {
                        Text(String(localized: "AI Dose Advice is off in Loop, so only the numbers are shown.", table: "LoopInsight", comment: "Insight: AI is off in Loop"))
                    }
                }
                if let problem = store.requestProblem {
                    Text(problem).foregroundColor(.orange)
                }
                if let error = store.errorMessage {
                    Text(error).foregroundColor(.red)
                }
            }
        }
    }

    private func periodSummary(_ period: LoopInsightPeriod) -> String {
        String(format: NSLocalizedString("%1$d %% in range · %2$@ mean · %3$d lows", tableName: "LoopInsight", comment: "Insight: a period's summary (1: percent in range)(2: mean mmol/L)(3: low episodes)"),
               period.timeInRangePercent, mmol(period.meanMmol), period.lowEpisodes)
    }
}

// MARK: - Rows

private func mmol(_ value: Double) -> String {
    value.formatted(.number.precision(.fractionLength(1)))
}

private func signed(_ value: Double) -> String {
    (value > 0 ? "+" : value < 0 ? "−" : "") + mmol(abs(value))
}

private let unitsSymbol = String(localized: "U", table: "LoopInsight", comment: "Symbol for insulin units")
private let hoursSymbol = String(localized: "h", table: "LoopInsight", comment: "Symbol for hours")

private struct SuggestionRow: View {
    /// Turning the suggestion on or undoing it from here, through Loop.
    struct Action {
        /// The set it is for, or «Both sets», when Loop keeps two.
        var setName: String?
        /// "activate" or "undo" while sent and not yet answered.
        var pending: String?
        var failure: String?
        var activate: () -> Void
        var undo: () -> Void
    }

    let suggestion: LoopInsightSuggestion
    /// The set it is for, when Loop keeps one for kindergarten days and one for home days.
    var setLabel: String? = nil
    var action: Action? = nil

    @State private var confirmsActivate = false
    @State private var confirmsUndo = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let setLabel {
                Text(verbatim: setLabel)
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.secondary)
            }
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: "\(title) \(String(format: "%02d", suggestion.startHour))–\(String(format: "%02d", suggestion.endHour))")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text(verbatim: "\(value(suggestion.current)) → \(value(suggestion.proposed)) \(unit)")
                    .font(.subheadline.monospacedDigit())
                    .foregroundColor(suggestion.givesMoreInsulin ? .orange : .blue)
            }
            Text(suggestion.reason)
                .font(.footnote)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if suggestion.isDone, suggestion.activatedAt == nil {
                Label {
                    Text(String(format: NSLocalizedString("Already done: it is %@ now", tableName: "LoopInsight", comment: "Insight: a suggestion whose setting already has the proposed value (1: value with unit)"), "\(value(suggestion.proposed)) \(unit)"))
                } icon: {
                    Image(systemName: "checkmark.circle.fill").foregroundColor(.green)
                }
                .font(.footnote)
            }
            if let action {
                actionRow(action)
            }
        }
        .padding(.vertical, 2)
        .opacity(suggestion.isDone && suggestion.activatedAt == nil ? 0.7 : 1)
        .alert(String(localized: "Turn On Suggestion?", table: "LoopInsight", comment: "Insight: title of the confirmation before turning a suggestion on from LoopFollow"), isPresented: $confirmsActivate) {
            Button(String(localized: "Turn On", table: "LoopInsight", comment: "Insight: confirm turning a suggestion on")) { action?.activate() }
            Button(String(localized: "Cancel", table: "LoopInsight", comment: "Insight: cancel"), role: .cancel) {}
        } message: {
            Text(confirmation)
        }
        .alert(String(localized: "Undo Suggestion?", table: "LoopInsight", comment: "Insight: title of the confirmation before undoing a suggestion from LoopFollow"), isPresented: $confirmsUndo) {
            Button(String(localized: "Undo", table: "LoopInsight", comment: "Insight: confirm undoing a suggestion"), role: .destructive) { action?.undo() }
            Button(String(localized: "Cancel", table: "LoopInsight", comment: "Insight: cancel"), role: .cancel) {}
        } message: {
            Text(String(format: String(localized: "Loop puts %1$@ %2$@ back to %3$@ %4$@.", table: "LoopInsight", comment: "Insight: undo confirmation (1: setting)(2: hours)(3: value)(4: unit)"), title.lowercased(), hours, value(suggestion.current), unit))
        }
    }

    private var hours: String {
        "\(String(format: "%02d", suggestion.startHour))–\(String(format: "%02d", suggestion.endHour))"
    }

    private var confirmation: String {
        var text = "\(title) \(hours): \(value(suggestion.current)) → \(value(suggestion.proposed)) \(unit)"
        if let setName = action?.setName {
            text += "\n" + setName
        }
        text += "\n\n" + String(localized: "Loop changes the setting after its next loop, within a few minutes, and checks first that it is still what the suggestion was made from. It can be undone afterwards.", table: "LoopInsight", comment: "Insight: what happens when a suggestion is turned on from LoopFollow")
        return text
    }

    @ViewBuilder
    private func actionRow(_ action: Action) -> some View {
        if let pending = action.pending {
            Label {
                Text(pending == "undo"
                    ? String(localized: "Sent – Loop undoes it within a few minutes", table: "LoopInsight", comment: "Insight: undo sent, waiting for Loop")
                    : String(localized: "Sent – Loop turns it on within a few minutes", table: "LoopInsight", comment: "Insight: activate sent, waiting for Loop"))
            } icon: {
                Image(systemName: "paperplane.fill")
            }
            .font(.footnote)
            .foregroundColor(.secondary)
        } else if let activatedAt = suggestion.activatedAt {
            HStack {
                Label {
                    Text(String(format: String(localized: "On since %@", table: "LoopInsight", comment: "Insight: a suggestion turned on (1: date and time)"), activatedAt.formatted(date: .abbreviated, time: .shortened)))
                } icon: {
                    Image(systemName: "checkmark.circle.fill").foregroundColor(.green)
                }
                .font(.footnote)
                Spacer()
                Button(String(localized: "Undo", table: "LoopInsight", comment: "Insight: button undoing a suggestion")) { confirmsUndo = true }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
        } else if suggestion.isOpen {
            Button {
                confirmsActivate = true
            } label: {
                Text(String(localized: "Turn On", table: "LoopInsight", comment: "Insight: button turning a suggestion on"))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
        }
        if let failure = action.failure {
            Label(failure, systemImage: "exclamationmark.triangle.fill")
                .font(.footnote)
                .foregroundColor(.red)
        }
    }

    private var title: String {
        switch suggestion.setting {
        case .carbRatio: return String(localized: "Carb ratio", table: "LoopInsight", comment: "Insight suggestion: carb ratio")
        case .insulinSensitivity: return String(localized: "Insulin sensitivity", table: "LoopInsight", comment: "Insight suggestion: insulin sensitivity")
        case .basalRate: return String(localized: "Basal rate", table: "LoopInsight", comment: "Insight suggestion: basal rate")
        }
    }

    private var unit: String {
        switch suggestion.setting {
        case .carbRatio: return "g/" + unitsSymbol
        case .insulinSensitivity: return "mmol/L/" + unitsSymbol
        case .basalRate: return unitsSymbol + "/" + hoursSymbol
        }
    }

    private func value(_ number: Double) -> String {
        number.formatted(.number.precision(.fractionLength(0 ... 2)))
    }
}

private struct LabeledValue: View {
    let label: String
    let value: String

    var body: some View {
        HStack {
            Text(label)
            Spacer()
            Text(value).foregroundColor(.secondary).multilineTextAlignment(.trailing)
        }
        .font(.subheadline)
    }
}

private struct PeriodRow: View {
    let period: LoopInsightPeriod
    let hoursAboveTen: Double

    var body: some View {
        HStack {
            stat("\(period.timeInRangePercent) %", String(localized: "in range", table: "LoopInsight", comment: "Insight: time in range label"))
            stat(mmol(period.meanMmol), String(localized: "mean", table: "LoopInsight", comment: "Insight: mean glucose label"))
            stat("\(period.lowEpisodes)", String(localized: "lows", table: "LoopInsight", comment: "Insight: low episodes label"))
            stat(hoursAboveTen.formatted(.number.precision(.fractionLength(1))) + " " + hoursSymbol, String(localized: "over 10", table: "LoopInsight", comment: "Insight: hours above 10 mmol/L label"))
        }
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.headline)
            Text(label).font(.caption).foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

private struct MealRow: View {
    let meal: LoopInsightMeal

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(meal.date.formatted(date: .omitted, time: .shortened)).font(.subheadline.monospacedDigit())
                Text(meal.foods.isEmpty ? "🍽" : meal.foods.joined(separator: " + ")).font(.subheadline).lineLimit(1)
                Spacer()
                Text(verbatim: "\(Int(meal.carbsGrams)) g · \(meal.bolusUnits.formatted(.number.precision(.fractionLength(0 ... 2)))) \(unitsSymbol)")
                    .font(.subheadline).foregroundColor(.secondary)
            }
            Text(curve)
                .font(.footnote)
                .foregroundColor(.secondary)
        }
    }

    private var curve: String {
        var parts: [String] = []
        if let start = meal.startMmol { parts.append(mmol(start)) }
        if let peak = meal.peakMmol { parts.append("↑ " + mmol(peak)) }
        if let after = meal.after3hMmol { parts.append("3 \(hoursSymbol) " + mmol(after)) }
        if let lowest = meal.lowestWithin4hMmol, lowest < 3.9 { parts.append("⚠︎ " + mmol(lowest)) }
        var text = parts.joined(separator: " → ")
        let flags = meal.flags.filter { $0 != .unfinished }
        if !flags.isEmpty {
            text += " · " + flags.map(Self.flagText).joined(separator: ", ")
        }
        if meal.flags.contains(.unfinished) {
            text += " · " + Self.flagText(.unfinished)
        }
        return text
    }

    static func flagText(_ flag: LoopInsightMeal.Flag) -> String {
        switch flag {
        case .extraCarbs: return String(localized: "extra carbs", table: "LoopInsight", comment: "Insight meal flag")
        case .correction: return String(localized: "correction", table: "LoopInsight", comment: "Insight meal flag")
        case .treatedLow: return String(localized: "treated low", table: "LoopInsight", comment: "Insight meal flag")
        case .startedLow: return String(localized: "started low", table: "LoopInsight", comment: "Insight meal flag")
        case .unfinished: return String(localized: "still going", table: "LoopInsight", comment: "Insight: a meal less than four hours ago")
        }
    }
}

private struct DaypartRow: View {
    let part: LoopInsightDaypart

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(part.name.capitalized).font(.subheadline.weight(.semibold))
                Spacer()
                if let week = part.last7Days, let month = part.last30Days {
                    Text(String(format: NSLocalizedString("%1$d %% · 30 d %2$d %%", tableName: "LoopInsight", comment: "Insight: time in range last 7 and 30 days (1: 7 days)(2: 30 days)"), week.timeInRangePercent, month.timeInRangePercent))
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
            }
            details
                .font(.caption)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 2)
    }

    /// One line of text that wraps as a sentence, with the worrying numbers in colour.
    private var details: Text {
        var parts: [Text] = []
        if let error = part.loopForecastError2hMmol {
            parts.append(Text(verbatim: "Loop\u{00A0}2\u{00A0}\(hoursSymbol)\u{00A0}\(signed(error))").foregroundColor(abs(error) >= 1.5 ? .orange : .secondary))
        }
        if part.cleanMeals > 0 {
            parts.append(Text(String(format: NSLocalizedString("%d meals", tableName: "LoopInsight", comment: "Insight: clean meals in a part of the day"), part.cleanMeals)).foregroundColor(.secondary))
            if let low = part.lowAfterMealPercent {
                parts.append(Text(String(format: NSLocalizedString("low after %d %%", tableName: "LoopInsight", comment: "Insight: share of meals followed by a low"), low)).foregroundColor(low >= 20 ? .red : .secondary))
            }
            if let high = part.highAt3hPercent {
                parts.append(Text(String(format: NSLocalizedString(">10 at 3 h %d %%", tableName: "LoopInsight", comment: "Insight: share of meals above 10 three hours on"), high)).foregroundColor(high >= 40 ? .orange : .secondary))
            }
        }
        guard let first = parts.first else { return Text(verbatim: "") }
        return parts.dropFirst().reduce(first) { $0 + Text(verbatim: "  ·  ").foregroundColor(.secondary) + $1 }
    }
}

private struct AdviceRow: View {
    let record: LoopInsightAdvice

    var body: some View {
        HStack {
            Text(record.date.formatted(.dateTime.weekday(.abbreviated).hour().minute()))
                .font(.footnote.monospacedDigit())
            Spacer()
            Text(verbatim: "AI \(record.suggestedUnits.formatted(.number.precision(.fractionLength(0 ... 2)))) / Loop \((record.loopUnits ?? 0).formatted(.number.precision(.fractionLength(0 ... 2)))) \(unitsSymbol)")
                .font(.footnote)
                .foregroundColor(record.accepted ? .purple : .secondary)
            if let after = record.after3hMmol {
                Text(verbatim: "→ \(mmol(after))")
                    .font(.footnote)
                    .foregroundColor(.secondary)
            }
            if let lowest = record.lowestWithin4hMmol, lowest < 3.9 {
                Image(systemName: "exclamationmark.triangle.fill").foregroundColor(.red).font(.footnote)
            }
        }
    }
}

/// A short headed list: the causes of today, or what to do.
private struct InsightList: View {
    let title: String
    let lines: [String]
    let symbol: String
    let color: Color

    var body: some View {
        if !lines.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.secondary)
                    .textCase(.uppercase)
                ForEach(lines, id: \.self) { line in
                    Label {
                        Text(line).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                    } icon: {
                        Image(systemName: symbol).foregroundColor(color)
                    }
                }
            }
            .padding(.vertical, 2)
        }
    }
}

/// Time in range day by day, the last two weeks: one bar a day, newest on the right.
private struct RecentDaysRow: View {
    let days: [LoopInsightDay]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(String(localized: "Last 14 days", table: "LoopInsight", comment: "Insight: time in range day by day"))
                Spacer()
                if let first = days.first, let last = days.last {
                    Text(verbatim: "\(first.timeInRangePercent) → \(last.timeInRangePercent) %")
                        .foregroundColor(.secondary)
                }
            }
            .font(.subheadline)
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(days, id: \.date) { day in
                    RoundedRectangle(cornerRadius: 2)
                        .fill(Self.color(day))
                        .frame(height: max(4, CGFloat(day.timeInRangePercent) * 0.4))
                        .frame(maxWidth: .infinity)
                        .accessibilityLabel(Text(verbatim: "\(day.date.formatted(.dateTime.weekday(.abbreviated).day())): \(day.timeInRangePercent) %"))
                }
            }
            .frame(height: 40, alignment: .bottom)
        }
    }

    static func color(_ day: LoopInsightDay) -> Color {
        if day.timeInRangePercent >= 70 { return .green.opacity(0.7) }
        if day.timeInRangePercent >= 50 { return .orange.opacity(0.7) }
        return .red.opacity(0.7)
    }
}

// MARK: - The rebuilt insight (Loop from 28 November 2026)

struct LoopInsightComplaint: Identifiable {
    var key: String
    var action: String
    var target: String?
    var id: String { key }
}

extension LoopInsightView {
    @ViewBuilder
    func v2Sections(_ status: LoopInsightStatus, _ analysis: LoopInsightAnalysis) -> some View {
        v2NowSection(status)
        if let ai = status.ai {
            v2TextSection(ai)
        }
        v2TodaySection(status, analysis)
        v2PatternSections(status, analysis)
        let suggestions = analysis.recommendations.filter { !$0.isStale }
        let sets = status.dayProfiles.flatMap { $0.enabled ? $0 : nil }
        if !suggestions.isEmpty {
            Section {
                ForEach(suggestions, id: \.self) { suggestion in
                    let setLabel = sets == nil ? nil : (suggestion.dayKind.map(LoopInsightDayProfiles.name) ?? String(localized: "Both sets", table: "LoopInsight", comment: "Insight: a suggestion for the evening or night, which both day sets share"))
                    SuggestionRow(suggestion: suggestion, setLabel: setLabel, action: suggestionAction(suggestion, setName: setLabel))
                }
            } header: {
                Text(String(localized: "Suggested Settings", table: "LoopInsight", comment: "Header of the suggested therapy settings changes in the insight tab"))
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(suggestions.contains { $0.id != nil }
                        ? String(localized: "Found by Loop in the patterns above, not by the AI. Turned on here or in Loop's insight tab; Loop checks it again first.", table: "LoopInsight", comment: "Insight: where settings suggestions come from, and that they can be turned on from LoopFollow")
                        : String(localized: "Found by Loop in the patterns above, not by the AI. Turned on in Loop's insight tab.", table: "LoopInsight", comment: "Insight: where settings suggestions come from and where they are turned on"))
                    if let sendProblem {
                        Text(sendProblem).foregroundColor(.orange)
                    }
                }
            }
        }
        if let dayProfiles = status.dayProfiles {
            v2DayProfilesSection(dayProfiles)
        }
        if let accuracy = status.accuracy, !accuracy.lines.isEmpty || accuracy.helpful + accuracy.notHelpful > 0 {
            Section {
                ForEach(accuracy.lines, id: \.kind) { line in
                    LabeledValue(
                        label: LoopInsightNowText.kindName(line.kind),
                        value: String(format: String(localized: "%1$d · right %2$d · wrong %3$d", table: "LoopInsight", comment: "Insight accuracy: assessments of a kind, right and wrong (1: count)(2: right)(3: wrong)"), line.count, line.right, line.wrong)
                    )
                }
                if accuracy.helpful + accuracy.notHelpful > 0 {
                    LabeledValue(label: String(localized: "Your rating", table: "LoopInsight", comment: "Insight accuracy: the family's thumbs up and down"), value: "👍 \(accuracy.helpful) · 👎 \(accuracy.notHelpful)")
                }
            } header: {
                Text(String(localized: "How It Has Gone · 14 Days", table: "LoopInsight", comment: "Insight: header of how the assessments of now have gone"))
            } footer: {
                Text(String(localized: "Each assessment is checked three hours later against what happened. Your comments go to the AI next time.", table: "LoopInsight", comment: "Insight accuracy: how assessments are checked"))
            }
        }
        if let profile = status.profile {
            v2AboutSection(profile)
        }
    }

    // MARK: Now

    @ViewBuilder
    private func v2NowSection(_ status: LoopInsightStatus) -> some View {
        let assessment = status.assessment.flatMap { Date().timeIntervalSince($0.date) < 45 * 60 ? $0 : nil }
        Section {
            if let assessment {
                VStack(alignment: .leading, spacing: 8) {
                    Label {
                        Text(LoopInsightNowText.title(assessment.kind)).font(.headline)
                    } icon: {
                        Image(systemName: Self.symbol(assessment.kind)).foregroundColor(Self.color(assessment.kind))
                    }
                    Text(LoopInsightNowText.situation(assessment) + " · " + assessment.date.formatted(date: .omitted, time: .shortened))
                        .font(.subheadline.monospacedDigit())
                        .foregroundColor(.secondary)
                    if assessment.without != nil || assessment.with != nil {
                        LoopInsightOutcomeComparison(assessment: assessment)
                    } else if let detail = LoopInsightNowText.detail(assessment) {
                        Text(detail).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                    }
                    if let loop = LoopInsightNowText.loop(assessment) {
                        Text(loop).font(.subheadline.weight(.medium))
                    }
                    feedbackButtons(feedback: assessment.feedback, key: "now-" + assessment.id, action: "now", target: assessment.id)
                }
                .padding(.vertical, 4)
            } else {
                Text(String(localized: "Loop works this out after each loop and shares it when it changes.", table: "LoopInsight", comment: "Insight now: no recent assessment from Loop"))
                    .font(.footnote)
                    .foregroundColor(.secondary)
            }
        } header: {
            Text(String(localized: "Now", table: "LoopInsight", comment: "Header of the situation now in the insight tab"))
        } footer: {
            if assessment?.without != nil {
                Text(String(localized: "Times like now in the last four weeks: glucose within 1.5, the same direction, about as much insulin on board, the same time of day ±3 h, no meal right after. Loop's recommendation is what to go by.", table: "LoopInsight", comment: "Insight now: what the comparison is built on"))
            }
        }
    }

    static func symbol(_ kind: String) -> String {
        switch kind {
        case "low": return "arrow.down.circle.fill"
        case "inRange": return "checkmark.circle.fill"
        case "correctionHelps": return "arrow.up.circle.fill"
        case "comesDown": return "arrow.down.right.circle.fill"
        case "mixed": return "arrow.left.arrow.right.circle.fill"
        default: return "questionmark.circle.fill"
        }
    }

    static func color(_ kind: String) -> Color {
        switch kind {
        case "low": return .red
        case "inRange", "comesDown": return .green
        case "correctionHelps": return .orange
        default: return .secondary
        }
    }

    // MARK: The AI's points

    private func v2TextSection(_ ai: LoopInsightAI) -> some View {
        Section {
            if !ai.headline.isEmpty {
                Text(ai.headline).font(.headline).fixedSize(horizontal: false, vertical: true)
            }
            ForEach(ai.highlights, id: \.self) { highlight in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Image(systemName: highlight.tone == "good" ? "checkmark.circle.fill" : highlight.tone == "problem" ? "exclamationmark.circle.fill" : "eye.circle.fill")
                        .foregroundColor(highlight.tone == "good" ? .green : highlight.tone == "problem" ? .red : .orange)
                    VStack(alignment: .leading, spacing: 2) {
                        if !highlight.title.isEmpty {
                            Text(highlight.title).font(.subheadline.weight(.semibold))
                        }
                        Text(highlight.detail).font(.subheadline).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.vertical, 2)
            }
            feedbackButtons(feedback: ai.feedback, key: "text-\(ai.createdAt.timeIntervalSince1970)", action: "text", target: nil)
        } header: {
            Text(String(localized: "Most Important", table: "LoopInsight", comment: "Insight: header of the AI's points"))
        } footer: {
            Text(String(format: String(localized: "Written by AI in Loop %@.", table: "LoopInsight", comment: "Insight: when the AI's points were written (1: day and time)"), ai.createdAt.formatted(.dateTime.weekday(.abbreviated).hour().minute())))
        }
    }

    // MARK: Today

    @ViewBuilder
    private func v2TodaySection(_ status: LoopInsightStatus, _ analysis: LoopInsightAnalysis) -> some View {
        let today = status.today.flatMap { Calendar.current.isDateInToday($0.computedAt) ? $0 : nil }
        let meals = analysis.todayMeals.filter { Calendar.current.isDateInToday($0.date) }
        Section {
            if let today, let period = today.period {
                PeriodRow(period: period, hoursAboveTen: today.hoursAboveTen)
            }
            ForEach(meals, id: \.date) { LoopInsightEpisodeRow(meal: $0) }
        } header: {
            Text(analysis.todayKind == "kindergarten"
                ? String(localized: "Today · Kindergarten Day", table: "LoopInsight", comment: "Insight: header of today on a kindergarten day")
                : String(localized: "Today · Home Day", table: "LoopInsight", comment: "Insight: header of today on a home day"))
        }
    }

    // MARK: Patterns

    @ViewBuilder
    private func v2PatternSections(_ status: LoopInsightStatus, _ analysis: LoopInsightAnalysis) -> some View {
        let kindergarten = analysis.slots.filter { $0.isKindergarten && $0.days >= 3 }
        let home = analysis.slots.filter { !$0.isKindergarten && $0.days >= 3 }
        if !kindergarten.isEmpty {
            Section {
                ForEach(kindergarten) { LoopInsightSlotRow(slot: $0) }
            } header: {
                Text(String(format: String(localized: "Kindergarten Days: %1$d of the last %2$d", table: "LoopInsight", comment: "Insight: header of the meal patterns on kindergarten days (1: kindergarten days)(2: days looked at)"), analysis.kindergartenDays, analysis.days))
            } footer: {
                Text(String(localized: "Each meal is followed until the next one starts. The dots are the last days, oldest first: glucose then, green under 10, orange over 10, red over 13.", table: "LoopInsight", comment: "Insight: how the meal patterns are read"))
            }
        }
        if !home.isEmpty {
            Section {
                ForEach(home) { LoopInsightSlotRow(slot: $0) }
                if let nights = analysis.nights {
                    LabeledValue(
                        label: String(localized: "Nights without food", table: "LoopInsight", comment: "Insight: nights without carbs"),
                        value: String(format: String(localized: "rose %1$d · fell %2$d · low %3$d of %4$d", table: "LoopInsight", comment: "Insight: nights that rose, fell and went low (1: rose)(2: fell)(3: low)(4: nights)"), nights.rising, nights.falling, nights.lowNights, nights.nights)
                    )
                }
            } header: {
                Text(String(format: String(localized: "Home Days: %1$d of the last %2$d", table: "LoopInsight", comment: "Insight: header of the meal patterns on home days (1: home days)(2: days looked at)"), analysis.homeDays, analysis.days))
            }
        }
        Section {
            if let days = status.longTerm?.recentDays, days.count >= 3 {
                RecentDaysRow(days: days)
            }
            if let weeks = status.longTerm?.weeks, weeks.count >= 2 {
                LabeledValue(label: String(localized: "Last 4 weeks", table: "LoopInsight", comment: "Insight: time in range week by week"), value: weeks.map { "\($0.period.timeInRangePercent)" }.joined(separator: " → ") + " %")
            }
            if analysis.bolusTiming.entries > 0 {
                LabeledValue(label: String(localized: "Bolus as the food was entered", table: "LoopInsight", comment: "Insight: share of carb entries with a bolus at the entry"), value: "\(analysis.bolusTiming.withBolusAtEntry) / \(analysis.bolusTiming.entries)")
            }
        } header: {
            Text(String(localized: "Days and Weeks", table: "LoopInsight", comment: "Insight: header of time in range day by day and week by week"))
        }
    }

    // MARK: Kindergarten and home settings

    private func v2DayProfilesSection(_ sets: LoopInsightDayProfiles, showsComparison: Bool = true) -> some View {
        Section {
            if sets.enabled {
                LabeledValue(label: String(localized: "In use now", table: "LoopInsight", comment: "Day sets: the set Loop uses now"), value: LoopInsightDayProfiles.name(sets.active))
                VStack(alignment: .leading, spacing: 8) {
                    Text(sets.forTomorrow
                        ? String(localized: "Tomorrow", table: "LoopInsight", comment: "Day sets: the choice is for tomorrow (after 17:00)")
                        : String(localized: "Today", table: "LoopInsight", comment: "Day sets: the choice is for today"))
                        .font(.subheadline.weight(.semibold))
                    HStack {
                        ForEach(["kindergarten", "home"], id: \.self) { kind in
                            Button {
                                send("day-" + kind, action: "day", text: kind == sets.planned ? "auto" : kind)
                            } label: {
                                Text(verbatim: LoopInsightDayProfiles.name(kind)).frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .tint(sets.wanted == kind ? .accentColor : .secondary)
                            .disabled(sets.wanted == kind)
                        }
                    }
                    if sets.chosen != nil {
                        Text(String(format: String(localized: "Chosen; the weekday says %@.", table: "LoopInsight", comment: "Day sets: the set was chosen against the weekday (1: set name)"), LoopInsightDayProfiles.name(sets.planned)))
                            .font(.footnote)
                            .foregroundColor(.secondary)
                    }
                    if sent.contains("day-kindergarten") || sent.contains("day-home") {
                        sentLabel
                    }
                }
                .padding(.vertical, 2)
                if let error = sets.lastError, sets.active != sets.wanted {
                    Text(String(format: String(localized: "Loop could not change set: %@. It tries again in ten minutes.", table: "LoopInsight", comment: "Day sets: changing set failed (1: error)"), error))
                        .font(.footnote)
                        .foregroundColor(.red)
                }
                if showsComparison, let kindergarten = sets.kindergarten, let home = sets.home {
                    LoopInsightDayProfilesComparison(kindergarten: kindergarten, home: home, startHour: sets.dayStartHour ?? 6, endHour: sets.dayEndHour ?? 17)
                }
                if sets.canEditSets {
                    ForEach(["kindergarten", "home"], id: \.self) { kind in
                        if let set = sets.set(kind) {
                            Button {
                                editingSet = DaySetTarget(kind: kind, isActive: sets.active == kind, set: set, dayStartHour: sets.dayStartHour ?? 6, dayEndHour: sets.dayEndHour ?? 17)
                            } label: {
                                HStack {
                                    Label(String(format: String(localized: "Change %@", table: "LoopInsight", comment: "Day sets: button opening the editor for one set (1: set name)"), LoopInsightDayProfiles.name(kind)), systemImage: "slider.horizontal.3")
                                    Spacer()
                                    if sets.active == kind {
                                        Text(String(localized: "in use", table: "LoopInsight", comment: "Day sets: next to the button for the set Loop uses now"))
                                            .font(.caption)
                                            .foregroundColor(.secondary)
                                    }
                                }
                            }
                        }
                    }
                } else {
                    Text(String(localized: "To change one set at a time from here, Loop needs an update.", table: "LoopInsight", comment: "Day sets: this Loop can't take changes to one set"))
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
            } else {
                Text(String(localized: "Loop can keep one set of carb ratio, insulin sensitivity and basal rate for kindergarten days and one for home days. Only 06–17 can differ.", table: "LoopInsight", comment: "Day sets: what they are, when they are off"))
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
                if sent.contains("day-on") {
                    sentLabel
                } else {
                    Button {
                        send("day-on", action: "day", text: "on")
                    } label: {
                        Text(String(localized: "Turn On Two Sets", table: "LoopInsight", comment: "Day sets: button turning them on"))
                    }
                }
            }
        } header: {
            Text(String(localized: "Kindergarten and Home Settings", table: "LoopInsight", comment: "Day sets: section header"))
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                Text(sets.canEditSets
                    ? String(localized: "Loop changes to the set for the next day at 17:00, by the kindergarten days. From 17:00 both sets are the same, so the evening and night are changed in the set in use. Therapy Settings under Remote Control also changes the set in use.", table: "LoopInsight", comment: "Day sets: how the set is chosen, and how the sets are changed from LoopFollow")
                    : String(localized: "Loop changes to the set for the next day at 17:00, by the kindergarten days. From 17:00 both sets are the same. Settings changed from here change the set in use.", table: "LoopInsight", comment: "Day sets: how the set is chosen, and what remote settings change"))
                if let sendProblem {
                    Text(sendProblem).foregroundColor(.orange)
                }
            }
        }
    }

    // MARK: About him

    private func v2AboutSection(_ profile: LoopInsightProfile, showsKindergarten: Bool = true) -> some View {
        Section {
            ForEach(profile.proposed) { note in
                VStack(alignment: .leading, spacing: 8) {
                    Label {
                        Text(note.text).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                    } icon: {
                        Image(systemName: "sparkles").foregroundColor(.purple)
                    }
                    if sent.contains("learned-" + note.id) {
                        sentLabel
                    } else {
                        HStack {
                            Button {
                                send("learned-" + note.id, action: "accept", target: note.id)
                            } label: {
                                Text(String(localized: "That's Right", table: "LoopInsight", comment: "Insight: accept a fact the AI has learned")).frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .tint(.green)
                            Button {
                                send("learned-" + note.id, action: "dismiss", target: note.id)
                            } label: {
                                Text(String(localized: "Not Right", table: "LoopInsight", comment: "Insight: dismiss a fact the AI has learned")).frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                }
                .padding(.vertical, 4)
            }
            ForEach(profile.notes) { note in
                Label {
                    Text(note.text).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: note.source == "learned" ? "sparkles" : "person.fill").foregroundColor(note.source == "learned" ? .purple : .secondary)
                }
            }
            // What was written here is shown at once, so it is plain that it was kept.
            ForEach(Self.pendingNotes(pendingNotesJSON, known: profile.notes.map(\.text))) { note in
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(note.text).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                        Text(String(localized: "Sent to Loop. Loop takes it at its next run, within about 5 minutes.", table: "LoopInsight", comment: "Insight profile: a fact written in LoopFollow that Loop has not taken yet"))
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } icon: {
                    Image(systemName: "paperplane.fill").foregroundColor(.secondary)
                }
            }
            HStack {
                TextField(String(localized: "Something it should know", table: "LoopInsight", comment: "Insight profile: placeholder for a new fact"), text: $newNote, axis: .vertical)
                    .focused($noteFocused)
                // In the row itself, where it can't be missed: the button above the keyboard
                // does not always come up on iOS 26.
                if noteFocused {
                    Button(String(localized: "Done", table: "LoopInsight", comment: "Insight: closes the keyboard")) {
                        noteFocused = false
                    }
                    .buttonStyle(.borderless)
                    .font(.subheadline)
                }
                Button {
                    sendNote()
                } label: {
                    Image(systemName: "plus.circle.fill")
                }
                .buttonStyle(.borderless)
                .disabled(newNote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            if showsKindergarten, !profile.kindergartenMeals.isEmpty {
                LabeledValue(
                    label: String(localized: "Kindergarten", table: "LoopInsight", comment: "Insight profile: header of kindergarten days and meals"),
                    value: Self.weekdays(profile.kindergartenWeekdays) + " · " + profile.kindergartenMeals.sorted { $0.minuteOfDay < $1.minuteOfDay }.map { String(format: "%02d:%02d", $0.minuteOfDay / 60, $0.minuteOfDay % 60) }.joined(separator: ", ")
                )
            }
        } header: {
            Text(String(localized: "About Him", table: "LoopInsight", comment: "Insight: header of what the family has told the insight"))
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                Text(String(localized: "The AI takes these as given. ✨ are things it noticed that you said were right. Kindergarten days and times are changed in Loop.", table: "LoopInsight", comment: "Insight profile in LoopFollow: what the facts are and where to change kindergarten days"))
                if let sendProblem {
                    Text(sendProblem).foregroundColor(.orange)
                }
            }
        }
    }

    static func weekdays(_ days: [Int]) -> String {
        let symbols = Calendar.current.shortWeekdaySymbols
        return days.sorted { ($0 + 5) % 7 < ($1 + 5) % 7 }.compactMap { (1 ... 7).contains($0) ? String(symbols[$0 - 1].prefix(2)) : nil }.joined(separator: " ")
    }

    // MARK: Feedback

    private var sentLabel: some View {
        Label {
            Text(String(localized: "Sent to Loop", table: "LoopInsight", comment: "Insight: feedback sent to Loop"))
        } icon: {
            Image(systemName: "paperplane.fill")
        }
        .font(.footnote)
        .foregroundColor(.secondary)
    }

    @ViewBuilder
    private func feedbackButtons(feedback: LoopInsightFeedback?, key: String, action: String, target: String?) -> some View {
        if let feedback {
            Label {
                Text(feedback.helpful
                    ? String(localized: "You found this helpful", table: "LoopInsight", comment: "Insight feedback given: helpful")
                    : String(localized: "You found this wrong", table: "LoopInsight", comment: "Insight feedback given: not helpful"))
                    + Text(verbatim: feedback.comment.map { " «\($0)»" } ?? "")
            } icon: {
                Image(systemName: feedback.helpful ? "hand.thumbsup.fill" : "hand.thumbsdown.fill")
            }
            .font(.footnote)
            .foregroundColor(.secondary)
        } else if sent.contains(key) {
            sentLabel
        } else {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 16) {
                    Button {
                        send(key, action: action, helpful: true, target: target)
                    } label: {
                        Label { Text(String(localized: "Helpful", table: "LoopInsight", comment: "Insight feedback button")) } icon: { Image(systemName: "hand.thumbsup") }
                    }
                    Button {
                        complaint = LoopInsightComplaint(key: key, action: action, target: target)
                    } label: {
                        Label { Text(String(localized: "Wrong", table: "LoopInsight", comment: "Insight feedback button: the assessment or text was wrong")) } icon: { Image(systemName: "hand.thumbsdown") }
                    }
                    Spacer()
                }
                .font(.footnote)
                .buttonStyle(.borderless)
                if let sendProblem {
                    Text(sendProblem).font(.footnote).foregroundColor(.orange)
                }
            }
        }
    }

    // MARK: The board (3 December 2026)

    /// Home's reading, for the number at the top of the insight.
    var liveGlucose: InsightBoardLiveGlucose? {
        guard let mgdl = latestBG.value, mgdl > 0, let seconds = latestBGTime.value else { return nil }
        return InsightBoardLiveGlucose(
            mmol: (Double(mgdl) / 18.0182 * 10).rounded() / 10,
            date: Date(timeIntervalSince1970: seconds),
            arrow: InsightBoardLiveGlucose.arrow(trend: Storage.shared.lastTrendCode.value)
        )
    }

    @ViewBuilder
    func v3Sections(_ status: LoopInsightStatus, _ board: InsightBoard) -> some View {
        // In groups since 4 December 2026, as in Loop: now; the settings with the choice of set
        // and the kindergarten days at the top; how it has gone; about him; about the insight.
        let shown = withLocalDecisions(board)
        InsightBoardSections(
            board: shown,
            activate: { sendActivation("activate", id: $0.id) },
            undo: { sendActivation("undo", id: $0.id) },
            decide: { sendDecision($0, $1) },
            progress: { boardProgress($0) },
            activateProposal: { sendProposal($0) },
            proposalProgress: { proposalProgress($0) },
            changeWatch: { text in send("watch-" + text, action: "watch", text: text) },
            reviewWatch: shown.highWatch?.openUnits != nil && Storage.shared.remoteType.value == .loopAPNS ? { AlarmManager.shared.reviewEveningWatch() } : nil,
            // The rest of the high watch's settings, on the same screen as from the alarms.
            watchMore: Storage.shared.nsWriteAuth.value && Storage.shared.eveningWatchLoopSettings.value?.canChangeFromHere == true
                ? AnyView(NavigationLink(EveningWatchText.changeInLoop) { EveningWatchRemoteSettingsView() })
                : nil,
            // Loop goes through the settings again at its next loop and shares the result.
            reviewAgain: Storage.shared.nsWriteAuth.value ? { askForReview() } : nil,
            live: liveGlucose,
            fetching: store.isLoading || store.requestedAt != nil,
            setup: {
                if let dayProfiles = status.dayProfiles {
                    v3SetSetup(dayProfiles, profile: status.profile)
                }
            },
            afterNow: {
                // Talk to the AI about now, a pattern or a wish, as in Loop.
                if LoopInsightChatClient.isAvailable {
                    InsightChatSection(
                        model: chat,
                        board: shown,
                        activate: { sendProposal($0) },
                        progress: { proposalProgress($0) },
                        remember: { send("note-" + $0, action: "note", text: $0) }
                    )
                }
            }
        )
        if let sendProblem {
            Section {
                Text(sendProblem).font(.footnote).foregroundColor(.orange)
            }
        }
        if let profile = status.profile {
            v2AboutSection(profile, showsKindergarten: status.dayProfiles == nil)
        }
        Section {
            DisclosureGroup {
                if let accuracy = status.accuracy, !accuracy.lines.isEmpty {
                    Text(String(localized: "Each assessment is checked three hours later against what happened. Your comments go to the AI next time.", table: "LoopInsight", comment: "Insight accuracy: how assessments are checked"))
                        .font(.caption)
                        .foregroundColor(.secondary)
                    ForEach(accuracy.lines, id: \.kind) { line in
                        LabeledValue(
                            label: LoopInsightNowText.kindName(line.kind),
                            value: String(format: String(localized: "%1$d · right %2$d · wrong %3$d", table: "LoopInsight", comment: "Insight accuracy: assessments of a kind, right and wrong (1: count)(2: right)(3: wrong)"), line.count, line.right, line.wrong)
                        )
                    }
                    if accuracy.helpful + accuracy.notHelpful > 0 {
                        LabeledValue(label: String(localized: "Your rating", table: "LoopInsight", comment: "Insight accuracy: the family's thumbs up and down"), value: "👍 \(accuracy.helpful) · 👎 \(accuracy.notHelpful)")
                    }
                } else {
                    Text(String(localized: "Nothing checked yet.", table: "LoopInsight", comment: "Insight accuracy: no assessments yet"))
                        .foregroundColor(.secondary)
                }
            } label: {
                Text(String(localized: "How the Assessments Have Gone", table: "LoopInsight", comment: "Insight: folded section of how the assessments of now have gone"))
            }
        } header: {
            Text(String(localized: "About the Insight", table: "LoopInsight", comment: "Insight: header of how the assessments have gone"))
        }
    }

    /// The rows about the sets at the top of the settings: which set Loop uses (or one set for
    /// every day), the kindergarten days that decide it, and changing each set.
    @ViewBuilder
    func v3SetSetup(_ sets: LoopInsightDayProfiles, profile: LoopInsightProfile?) -> some View {
        let selection = sets.enabled ? sets.wanted : "one"
        VStack(alignment: .leading, spacing: 8) {
            Text(sets.forTomorrow
                ? String(localized: "The set tomorrow", table: "LoopInsight", comment: "Insight settings: which set Loop uses tomorrow (after 17:00)")
                : String(localized: "The set today", table: "LoopInsight", comment: "Insight settings: which set Loop uses today"))
                .font(.subheadline.weight(.semibold))
            Picker(selection: Binding(
                get: { selection },
                set: { choice in
                    switch choice {
                    case "one":
                        if sets.enabled { confirmsOneSet = true }
                    default:
                        if sets.enabled {
                            send("day-" + choice, action: "day", text: choice == sets.planned ? "auto" : choice)
                        } else {
                            send("day-on", action: "day", text: "on")
                        }
                    }
                }
            )) {
                Text(verbatim: LoopInsightDayProfiles.name("kindergarten")).tag("kindergarten")
                Text(verbatim: LoopInsightDayProfiles.name("home")).tag("home")
                Text(String(localized: "One Set", table: "LoopInsight", comment: "Insight settings: the same settings every day, no kindergarten and home sets")).tag("one")
            } label: {
                EmptyView()
            }
            .pickerStyle(.segmented)

            if !sets.enabled {
                Text(String(localized: "The same settings every day. Choose Kindergarten or Home to keep one set for each: only 06–17 can differ, and both start as a copy of the settings now.", table: "LoopInsight", comment: "Insight settings: what one set means and what choosing a set does"))
                    .font(.footnote)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else if sets.chosen != nil {
                Text(String(format: String(localized: "Chosen; the weekday says %@.", table: "LoopInsight", comment: "Day sets: the set was chosen against the weekday (1: set name)"), LoopInsightDayProfiles.name(sets.planned)))
                    .font(.footnote)
                    .foregroundColor(.secondary)
            }
            if let error = sets.lastError, sets.enabled, sets.active != sets.wanted {
                Text(String(format: String(localized: "Loop could not change set: %@. It tries again in ten minutes.", table: "LoopInsight", comment: "Day sets: changing set failed (1: error)"), error))
                    .font(.footnote)
                    .foregroundColor(.red)
            }
            if sent.contains("day-kindergarten") || sent.contains("day-home") || sent.contains("day-on") || sent.contains("day-off") {
                sentLabel
            }
        }
        .padding(.vertical, 2)
        .alert(String(localized: "Use One Set?", table: "LoopInsight", comment: "Day sets: title of the confirmation before turning them off"), isPresented: $confirmsOneSet) {
            Button(String(localized: "Use One Set", table: "LoopInsight", comment: "Day sets: button turning them off"), role: .destructive) {
                send("day-off", action: "day", text: "off")
            }
            Button(String(localized: "Cancel", table: "LoopInsight"), role: .cancel) {}
        } message: {
            Text(String(localized: "Loop keeps the settings in use now. The other set is forgotten.", table: "LoopInsight", comment: "Day sets: what turning them off does"))
        }

        if sets.enabled {
            if let profile, !profile.kindergartenWeekdays.isEmpty || !profile.kindergartenMeals.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    LabeledValue(
                        label: String(localized: "Kindergarten Days", table: "LoopInsight", comment: "Insight settings: the weekdays and meal times that make a kindergarten day"),
                        value: ([Self.weekdays(profile.kindergartenWeekdays)] + [profile.kindergartenMeals.sorted { $0.minuteOfDay < $1.minuteOfDay }.map { String(format: "%02d:%02d", $0.minuteOfDay / 60, $0.minuteOfDay % 60) }.joined(separator: ", ")]).filter { !$0.isEmpty }.joined(separator: " · ")
                    )
                    Text(String(localized: "Changed in Loop's insight.", table: "LoopInsight", comment: "Insight settings: kindergarten days can only be changed in Loop"))
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            if sets.canEditSets {
                ForEach(["kindergarten", "home"], id: \.self) { kind in
                    if let set = sets.set(kind) {
                        Button {
                            editingSet = DaySetTarget(kind: kind, isActive: sets.active == kind, set: set, dayStartHour: sets.dayStartHour ?? 6, dayEndHour: sets.dayEndHour ?? 17)
                        } label: {
                            HStack {
                                Label(String(format: String(localized: "Change %@", table: "LoopInsight", comment: "Day sets: button opening the editor for one set (1: set name)"), LoopInsightDayProfiles.name(kind)), systemImage: "slider.horizontal.3")
                                Spacer()
                                if sets.active == kind {
                                    Text(String(localized: "in use", table: "LoopInsight", comment: "Day sets: next to the button for the set Loop uses now"))
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    /// How a change sent from here is going, from what Loop has answered.
    private func boardProgress(_ change: InsightBoard.Change) -> InsightBoardChangeProgress {
        let id = change.id
        let result = status?.remoteActivation.flatMap { $0.target == id ? $0 : nil }
        func sentAt(_ action: String) -> Date? { activationSent[action + "-" + id] }
        func answered(after date: Date) -> Bool { result.map { $0.date > date.addingTimeInterval(-60) } ?? false }
        if let result, !result.ok, Date().timeIntervalSince(result.date) < 3600, sentAt(result.action).map({ answered(after: $0) }) ?? true {
            return .failed(result.message ?? String(localized: "Loop didn't change the setting.", table: "LoopInsight", comment: "Insight: Loop turned down a suggestion sent from LoopFollow, without a reason"))
        }
        if let date = sentAt("activate"), change.state == .open, !answered(after: date) { return .sent }
        if let date = sentAt("undo"), change.state == .done, !answered(after: date) { return .sent }
        return .idle
    }

    /// «Activate» or «Undo» for a suggestion, when Loop can take it from here.
    fileprivate func suggestionAction(_ suggestion: LoopInsightSuggestion, setName: String?) -> SuggestionRow.Action? {
        guard let id = suggestion.id else { return nil }
        let result = status?.remoteActivation.flatMap { $0.target == id ? $0 : nil }
        func sentAt(_ action: String) -> Date? { activationSent[action + "-" + id] }
        // Loop's clock and this phone's may differ a little.
        func answered(after date: Date) -> Bool { result.map { $0.date > date.addingTimeInterval(-60) } ?? false }

        var pending: String?
        if let date = sentAt("activate"), suggestion.activatedAt == nil, !suggestion.isDone, !answered(after: date) {
            pending = "activate"
        } else if let date = sentAt("undo"), suggestion.activatedAt != nil, !answered(after: date) {
            pending = "undo"
        }
        var failure: String?
        if let result, !result.ok, Date().timeIntervalSince(result.date) < 3600,
           sentAt(result.action).map({ answered(after: $0) }) ?? true
        {
            failure = result.message ?? String(localized: "Loop didn't change the setting.", table: "LoopInsight", comment: "Insight: Loop turned down a suggestion sent from LoopFollow, without a reason")
        }
        return SuggestionRow.Action(
            setName: setName,
            pending: pending,
            failure: failure,
            activate: { sendActivation("activate", id: id) },
            undo: { sendActivation("undo", id: id) }
        )
    }

    /// What to say about the review: Loop's own word once it has reacted to what was asked for
    /// here (it is at it, it has a new review, or it says why not); until then that it was sent,
    /// and after a quarter of an hour that Loop has not answered. Never a wait without an end.
    static func reviewStatus(_ board: InsightBoard, askedAt: Date?, now: Date = Date()) -> InsightBoard.ReviewStatus? {
        guard let asked = askedAt, now.timeIntervalSince(asked) < 6 * 3600 else { return board.reviewStatus }
        let slack = asked.addingTimeInterval(-30)
        let reacted = board.reviewingSince != nil
            || board.reviewStatus?.state == InsightBoard.ReviewStatus.working
            || (board.review?.createdAt ?? .distantPast) > slack
            || (board.reviewStatus?.date ?? .distantPast) > slack
        if reacted { return board.reviewStatus }
        let state = now.timeIntervalSince(asked) < 15 * 60 ? InsightBoard.ReviewStatus.asked : InsightBoard.ReviewStatus.noAnswer
        return InsightBoard.ReviewStatus(state: state, date: asked, detail: nil)
    }

    /// The board with what was decided here and not yet seen back from Loop.
    private func withLocalDecisions(_ board: InsightBoard) -> InsightBoard {
        var board = board
        board.reviewStatus = Self.reviewStatus(board, askedAt: reviewAskedAt)
        guard !localDecisions.isEmpty else { return board }
        if var review = board.review {
            review.findings = review.findings.map { finding in
                guard let topic = finding.proposal?.topic, let local = localDecisions[topic] else { return finding }
                var finding = finding
                finding.proposal?.decision = local
                return finding
            }
            board.review = review
        }
        board.settings = board.settings.map { check in
            guard var change = check.change, let local = localDecisions[change.topic] else { return check }
            var check = check
            change.decision = local
            check.change = change
            return check
        }
        if var ai = board.ai {
            ai.proposals = ai.proposals.map { proposal in
                guard let local = localDecisions[proposal.topic] else { return proposal }
                var proposal = proposal
                proposal.decision = local
                return proposal
            }
            board.ai = ai
        }
        return board
    }

    /// Holds a change back or marks it, here at once and in Loop after its next loop.
    private func sendDecision(_ change: InsightBoard.Change, _ decision: InsightBoard.Decision?) {
        localDecisions[change.topic] = .some(decision)
        Task {
            let ok = await LoopInsightFeedbackSender.send(
                action: "decide",
                comment: decision?.comment,
                target: change.id,
                text: decision?.kind.rawValue ?? "none",
                until: decision?.until
            )
            if ok {
                sendProblem = nil
                for delay in [150, 330] {
                    try? await Task.sleep(nanoseconds: UInt64(delay) * 1_000_000_000)
                    await store.refresh(force: true)
                }
            } else {
                localDecisions[change.topic] = nil
                sendProblem = Storage.shared.nsWriteAuth.value
                    ? String(localized: "Couldn't send it to Loop: Nightscout didn't take it. Try again.", table: "LoopInsight", comment: "Insight: sending feedback to Nightscout failed")
                    : String(localized: "LoopFollow can only read Nightscout, so it can't send this to Loop. Give LoopFollow a token with the careportal role (Settings → Nightscout).", table: "LoopInsight", comment: "Insight: feedback could not be sent, the Nightscout token can't write")
            }
        }
    }

    /// A change the AI chat proposed, sent to Loop, which checks it and carries it out.
    private func sendProposal(_ proposal: InsightChatProposal) {
        guard let data = try? JSONEncoder().encode(proposal), let json = String(data: data, encoding: .utf8) else { return }
        Task {
            if await LoopInsightFeedbackSender.send(action: "proposal", target: proposal.id, text: json) {
                activationSent["proposal-" + proposal.id] = Date()
                sendProblem = nil
                for delay in [150, 330] {
                    try? await Task.sleep(nanoseconds: UInt64(delay) * 1_000_000_000)
                    await store.refresh(force: true)
                }
            } else {
                sendProblem = Storage.shared.nsWriteAuth.value
                    ? String(localized: "Couldn't send it to Loop: Nightscout didn't take it. Try again.", table: "LoopInsight", comment: "Insight: sending feedback to Nightscout failed")
                    : String(localized: "LoopFollow can only read Nightscout, so it can't send this to Loop. Give LoopFollow a token with the careportal role (Settings → Nightscout).", table: "LoopInsight", comment: "Insight: feedback could not be sent, the Nightscout token can't write")
            }
        }
    }

    /// How a proposal sent from here is going, from what Loop has answered.
    private func proposalProgress(_ proposal: InsightChatProposal) -> InsightBoardChangeProgress {
        guard let sent = activationSent["proposal-" + proposal.id] else { return .idle }
        guard let result = status?.remoteActivation, result.target == proposal.id, result.date > sent.addingTimeInterval(-60) else { return .sent }
        if result.ok { return .done }
        return .failed(result.message ?? String(localized: "Loop didn't change the setting.", table: "LoopInsight", comment: "Insight: Loop turned down a suggestion sent from LoopFollow, without a reason"))
    }

    private func sendActivation(_ action: String, id: String) {
        Task {
            if await LoopInsightFeedbackSender.send(action: action, target: id) {
                activationSent[action + "-" + id] = Date()
                sendProblem = nil
                // Loop reads it after its next loop, at most every two minutes, and shares the result.
                for delay in [150, 330] {
                    try? await Task.sleep(nanoseconds: UInt64(delay) * 1_000_000_000)
                    await store.refresh(force: true)
                }
            } else {
                sendProblem = Storage.shared.nsWriteAuth.value
                    ? String(localized: "Couldn't send it to Loop: Nightscout didn't take it. Try again.", table: "LoopInsight", comment: "Insight: sending feedback to Nightscout failed")
                    : String(localized: "LoopFollow can only read Nightscout, so it can't send this to Loop. Give LoopFollow a token with the careportal role (Settings → Nightscout).", table: "LoopInsight", comment: "Insight: feedback could not be sent, the Nightscout token can't write")
            }
        }
    }

    func send(_ key: String, action: String, helpful: Bool? = nil, comment: String? = nil, target: String? = nil, text: String? = nil) {
        Task {
            if await LoopInsightFeedbackSender.send(action: action, helpful: helpful, comment: comment, target: target, text: text) {
                sent.insert(key)
                sendProblem = nil
            } else {
                sendProblem = Storage.shared.nsWriteAuth.value
                    ? String(localized: "Couldn't send it to Loop: Nightscout didn't take it. Try again.", table: "LoopInsight", comment: "Insight: sending feedback to Nightscout failed")
                    : String(localized: "LoopFollow can only read Nightscout, so it can't send this to Loop. Give LoopFollow a token with the careportal role (Settings → Nightscout).", table: "LoopInsight", comment: "Insight: feedback could not be sent, the Nightscout token can't write")
            }
        }
    }
}

/// The daytime of both sets, stretch by stretch where either changes.
private struct LoopInsightDayProfilesComparison: View {
    let kindergarten: LoopInsightDayProfiles.Set
    let home: LoopInsightDayProfiles.Set
    let startHour: Int
    let endHour: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(verbatim: String(format: "%02d–%02d", startHour, endHour))
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.secondary)
                Spacer()
                Text(verbatim: "🏫").frame(width: 56, alignment: .trailing)
                Text(verbatim: "🏠").frame(width: 56, alignment: .trailing)
            }
            block(String(localized: "Carb ratio", table: "LoopInsight", comment: "Insight suggestion: carb ratio"), unit: "g/E", kindergarten.carbRatio, home.carbRatio, digits: 1)
            block(String(localized: "Insulin sensitivity", table: "LoopInsight", comment: "Insight suggestion: insulin sensitivity"), unit: "mmol/L/E", kindergarten.insulinSensitivityMmol, home.insulinSensitivityMmol, digits: 1)
            block(String(localized: "Basal rate", table: "LoopInsight", comment: "Insight suggestion: basal rate"), unit: "E/t", kindergarten.basalRate, home.basalRate, digits: 2)
        }
        .padding(.vertical, 4)
    }

    private func block(_ title: String, unit: String, _ first: [LoopInsightDayProfiles.Item], _ second: [LoopInsightDayProfiles.Item], digits: Int) -> some View {
        let rows = LoopInsightDayProfiles.rows(first, second, from: Double(startHour * 3600), to: Double(endHour * 3600))
        return VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: "\(title) (\(unit))").font(.footnote.weight(.semibold))
            ForEach(rows, id: \.start) { row in
                HStack {
                    Text(verbatim: "\(Self.clock(row.start))–\(Self.clock(row.end))").foregroundColor(.secondary)
                    Spacer()
                    Text(verbatim: Self.number(row.kindergarten, digits)).frame(width: 56, alignment: .trailing)
                    Text(verbatim: Self.number(row.home, digits)).frame(width: 56, alignment: .trailing)
                }
                .font(.footnote.monospacedDigit())
                .foregroundColor(abs(row.kindergarten - row.home) > 1e-6 ? .primary : .secondary)
            }
        }
    }

    static func clock(_ seconds: Double) -> String {
        let total = Int(seconds)
        return String(format: "%02d", total / 3600) + (total % 3600 == 0 ? "" : String(format: ":%02d", total % 3600 / 60))
    }

    static func number(_ value: Double, _ digits: Int) -> String {
        value.formatted(.number.precision(.fractionLength(0 ... digits)))
    }
}

/// What followed the times like now, without and with a correction, side by side.
private struct LoopInsightOutcomeComparison: View {
    let assessment: LoopInsightAssessment

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            column(String(localized: "Without more insulin", table: "LoopInsight", comment: "Insight now: column for similar times without a correction"), assessment.without)
            column(String(localized: "With a correction", table: "LoopInsight", comment: "Insight now: column for similar times with a correction"), assessment.with.flatMap { $0.count >= 2 ? $0 : nil })
        }
    }

    private func column(_ title: String, _ group: LoopInsightOutcomeGroup?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption.weight(.semibold)).foregroundColor(.secondary)
            if let group {
                Text(String(format: String(localized: "%1$@ after 2 h", table: "LoopInsight", comment: "Insight now: median glucose two hours on (1: glucose)"), mmol(group.median2h)))
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundColor(endColor(group.median2h))
                Text(String(format: String(localized: "over 10: %1$d of %2$d", table: "LoopInsight", comment: "Insight now: times over 10 two hours on (1: times)(2: of)"), group.over10, group.count))
                    .font(.caption.monospacedDigit())
                Text(String(format: String(localized: "under 4: %1$d of %2$d", table: "LoopInsight", comment: "Insight now: times under 4 within three hours (1: times)(2: of)"), group.under4, group.count))
                    .font(.caption.monospacedDigit())
                    .foregroundColor(group.under4 > 0 ? .red : .primary)
                if let units = group.medianUnits {
                    Text(String(format: String(localized: "median %@ U given", table: "LoopInsight", comment: "Insight now: median correction given (1: units)"), LoopInsightNowText.units(units)))
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            } else {
                Text(String(localized: "Too few times", table: "LoopInsight", comment: "Insight now: fewer than two similar times in this column"))
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

private func endColor(_ value: Double?) -> Color {
    guard let value else { return Color.secondary.opacity(0.25) }
    if value < 3.9 { return .red }
    if value > 13 { return .red.opacity(0.75) }
    if value > 10 { return .orange }
    return .green
}

/// A meal today: when, what, how much, and how glucose went until the next meal.
private struct LoopInsightEpisodeRow: View {
    let meal: LoopInsightEpisode

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline) {
                Text(meal.date.formatted(date: .omitted, time: .shortened)).font(.subheadline.monospacedDigit())
                Text(meal.slotName).font(.subheadline.weight(.semibold))
                Spacer()
                Text(verbatim: "\(Int(meal.carbsGrams)) g · \(LoopInsightNowText.units(meal.bolusUnits)) \(unitsSymbol)")
                    .font(.subheadline.monospacedDigit())
                    .foregroundColor(.secondary)
            }
            if !meal.foods.isEmpty {
                Text(meal.foods.joined(separator: " + ")).font(.caption).foregroundColor(.secondary).lineLimit(1)
            }
            curve.font(.footnote.monospacedDigit())
        }
        .padding(.vertical, 1)
    }

    private var curve: Text {
        var text = Text(verbatim: meal.startMmol.map(mmol) ?? "–")
        if let peak = meal.peakMmol {
            text = text + Text(verbatim: "  ↑ \(mmol(peak))").foregroundColor(.secondary)
        }
        if meal.end <= Date() {
            let label = meal.endIsNextMeal
                ? String(localized: "at next meal", table: "LoopInsight", comment: "Insight: glucose when the next meal started")
                : String(localized: "after 3 h", table: "LoopInsight", comment: "Insight: glucose three hours after a meal")
            text = text + Text(verbatim: "  →  ") + Text(verbatim: "\(meal.endMmol.map(mmol) ?? "–") ").foregroundColor(endColor(meal.endMmol)).bold() + Text(verbatim: label).foregroundColor(.secondary)
        } else {
            text = text + Text(verbatim: "  · ") + Text(String(localized: "still going", table: "LoopInsight", comment: "Insight: a meal less than four hours ago")).foregroundColor(.secondary)
        }
        if meal.wentLow, let lowest = meal.lowestMmol {
            text = text + Text(verbatim: "  ⚠︎ \(mmol(lowest))").foregroundColor(.red)
        }
        return text
    }
}

/// A meal over the last weeks: how often it ends high or goes low, with a dot per day.
private struct LoopInsightSlotRow: View {
    let slot: LoopInsightSlot

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(slot.slotName).font(.subheadline.weight(.semibold))
                Text(slot.timeLabel).font(.subheadline.monospacedDigit()).foregroundColor(.secondary)
                Spacer()
                HStack(spacing: 3) {
                    ForEach(Array(slot.recentEnds.enumerated()), id: \.offset) { _, end in
                        Circle().fill(endColor(end)).frame(width: 9, height: 9)
                    }
                }
            }
            summary
                .font(.caption)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 2)
    }

    private var summary: Text {
        let endsAt = slot.endsAtNextMeal
            ? String(localized: "at the next meal", table: "LoopInsight", comment: "Insight: a meal pattern, glucose when the next meal starts")
            : String(localized: "after 3 h", table: "LoopInsight", comment: "Insight: glucose three hours after a meal")
        var text = Text(String(format: String(localized: "Over 10 %1$@ %2$d of %3$d days", table: "LoopInsight", comment: "Insight: a meal pattern (1: at the next meal or after 3 h)(2: days)(3: of days)"), endsAt, slot.endHighDays, slot.days))
            .foregroundColor(slot.endHighDays * 2 >= slot.days && slot.days >= 5 ? .orange : .primary)
        if let end = slot.medianEndMmol {
            text = text + Text(verbatim: " (\(mmol(end)))").foregroundColor(.secondary)
        }
        text = text + Text(verbatim: " · ") + Text(String(format: String(localized: "low %d", table: "LoopInsight", comment: "Insight: days a meal was followed by a low (1: days)"), slot.lowDays))
            .foregroundColor(slot.lowDays > 0 ? .red : .secondary)
        if let given = slot.medianGramsPerUnit, given <= 40 {
            let ratio = { (value: Double) in value.formatted(.number.precision(.fractionLength(0 ... 1))) }
            let line = slot.settingGramsPerUnit.map {
                String(format: String(localized: "given %1$@ g/U, set %2$@", table: "LoopInsight", comment: "Insight: carbs per unit actually given for a meal, and the carb ratio in Loop (1: given)(2: setting)"), ratio(given), ratio($0))
            } ?? String(format: String(localized: "given %@ g/U", table: "LoopInsight", comment: "Insight: carbs per unit actually given for a meal (1: g/U)"), ratio(given))
            text = text + Text(verbatim: " · ") + Text(line).foregroundColor(.secondary)
        }
        return text
    }
}

/// Why something was wrong, in the family's words, for the AI to take into account.
private struct LoopInsightComplaintSheet: View {
    let save: (String?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var comment = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(String(localized: "For example: he was at a birthday party", table: "LoopInsight", comment: "Insight feedback: placeholder for why it was wrong"), text: $comment, axis: .vertical)
                        .lineLimit(3 ... 6)
                } header: {
                    Text(String(localized: "What Was Wrong?", table: "LoopInsight", comment: "Insight feedback: header of the comment"))
                } footer: {
                    Text(String(localized: "Optional. Loop keeps it with the assessment and gives it to the AI next time.", table: "LoopInsight", comment: "Insight feedback in LoopFollow: what happens to the comment"))
                }
            }
            .navigationTitle(String(localized: "Wrong", table: "LoopInsight", comment: "Insight feedback button: the assessment or text was wrong"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "Cancel", table: "LoopInsight", comment: "Insight feedback: cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "Send", table: "LoopInsight", comment: "Insight feedback: send the comment to Loop")) {
                        save(comment.isEmpty ? nil : comment)
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium])
    }
}
