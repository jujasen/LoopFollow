// LoopFollow
// LoopSettingsPart.swift

import SwiftUI

// One settings page in two parts (Julia, 18 December 2026): Loop's settings, which are changed
// from here and sent to Loop on his phone, and LoopFollow's own, which are only about this phone.
// The rows are built and look like the ones in Loop's Settings: a large picture, a title and a
// grey line saying what is behind it.

/// A row as in Loop's Settings.
struct LoopStyleRow<Icon: View>: View {
    let title: String
    var detail: String = ""
    @ViewBuilder let icon: () -> Icon

    var body: some View {
        HStack(spacing: 15) {
            icon()
                .frame(width: 38, height: 38)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .foregroundStyle(.primary)
                if !detail.isEmpty {
                    Text(detail)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }
}

/// An SF Symbol drawn the way Loop draws its settings pictures: large and in one colour.
struct LoopSymbol: View {
    let name: String
    let tint: Color

    init(_ name: String, _ tint: Color) {
        self.name = name
        self.tint = tint
    }

    var body: some View {
        Image(systemName: name)
            .resizable()
            .scaledToFit()
            .frame(width: 28, height: 28)
            .foregroundStyle(tint)
    }
}

/// The large header over each of the two parts of the page.
struct SettingsPartHeader: View {
    let title: String
    let caption: String
    /// The first section's own header, under the part's.
    var section: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            // Explicit colours: inside a list header «primary» is drawn grey.
            Text(title)
                .font(.title2.weight(.bold))
                .foregroundColor(Color(.label))
            Text(caption)
                .font(.footnote)
                .foregroundColor(Color(.secondaryLabel))
                .fixedSize(horizontal: false, vertical: true)
            if let section {
                Text(section)
                    .font(.headline)
                    .foregroundColor(Color(.secondaryLabel))
                    .padding(.top, 16)
            }
        }
        .textCase(nil)
        .padding(.top, 10)
        .padding(.bottom, 4)
        .accessibilityAddTraits(.isHeader)
    }
}

/// What is shown over the page, as Loop shows its pump and CGM.
enum LoopSettingsSheet: Identifiable {
    case pump
    case cgm
    case aboutWalter

    var id: Int {
        switch self {
        case .pump: return 0
        case .cgm: return 1
        case .aboutWalter: return 2
        }
    }
}

/// The rows of the Loop part, in the order of Loop's own Settings.
enum LoopSettingsItem: String, CaseIterable, Identifiable {
    case alerts
    case therapy
    case daySets
    case history
    case pump
    case cgm
    case favorites
    case highWatch
    case aboutWalter

    var id: String { rawValue }

    var title: String {
        switch self {
        case .alerts: return LoopAlertText.title
        case .therapy: return String(localized: "Therapy Settings", table: "RemoteControl")
        case .daySets: return "Innstillingssett"
        case .history: return SettingsHistoryText.title
        case .pump: return DeviceStatusSnapshot.current.pumpKind == .omnipod ? "Omnipod" : DeviceStatusSnapshot.current.pumpKind.shortName
        case .cgm: return DeviceStatusSnapshot.current.sensorKind.displayName
        case .favorites: return String(localized: "Favorite Foods")
        case .highWatch: return EveningWatchText.name
        case .aboutWalter: return "Om Walter"
        }
    }

    var detail: String {
        switch self {
        case .alerts: return "Nivå, lyd og demping"
        case .therapy: return String(localized: "Basal, carb ratio, sensitivity, target", table: "RemoteControl")
        case .daySets: return "Barnehage og hjemme, endres hver for seg"
        case .history: return SettingsHistoryText.linkSubtitle
        case .pump: return "Insulinpumpe"
        case .cgm: return "Kontinuerlig glukosemåler"
        case .favorites: return "Gjør karboregistrering enklere"
        case .highWatch: return "En korreksjon når blodsukkeret blir høyt"
        case .aboutWalter: return "Det AI-en vet, og barnehagedagene"
        }
    }

    /// For the search field.
    var symbol: String {
        switch self {
        case .alerts: return "bell.fill"
        case .therapy: return "list.bullet.clipboard"
        case .daySets: return "calendar.badge.clock"
        case .history: return "clock.arrow.circlepath"
        case .pump: return "cross.vial.fill"
        case .cgm: return "sensor.tag.radiowaves.forward.fill"
        case .favorites: return "star.fill"
        case .highWatch: return "chart.line.uptrend.xyaxis"
        case .aboutWalter: return "sparkles"
        }
    }

    var keywords: [String] {
        switch self {
        case .alerts: return ["varsel", "varsler", "alarm", "lyd", "demp", "kritisk", "alerts"]
        case .therapy: return ["basal", "karbofaktor", "følsomhet", "isf", "mål", "behandling", "terapi", "therapy"]
        case .daySets: return ["sett", "barnehage", "hjemme", "profil"]
        case .history: return ["historikk", "angre", "endring", "history"]
        case .pump: return ["pumpe", "pod", "omnipod", "reservoar", "insulin"]
        case .cgm: return ["sensor", "dexcom", "cgm", "måler"]
        case .favorites: return ["favoritt", "mat", "måltid", "favorites"]
        case .highWatch: return ["høyvakt", "kveldsvakt", "korreksjon", "vakt"]
        case .aboutWalter: return ["kompass", "ai", "innsikt", "barnehagedager", "fakta"]
        }
    }

    /// Whether the row sends something to Loop, and so needs remote control to be set up.
    var sendsToLoop: Bool {
        switch self {
        case .therapy, .daySets, .history, .highWatch: return true
        case .alerts, .pump, .cgm, .favorites, .aboutWalter: return false
        }
    }

    /// Opened over the page, not pushed.
    var sheet: LoopSettingsSheet? {
        switch self {
        case .pump: return .pump
        case .cgm: return .cgm
        case .aboutWalter: return .aboutWalter
        default: return nil
        }
    }

    @ViewBuilder
    var icon: some View {
        switch self {
        case .alerts: LoopSymbol("bell.fill", .red)
        case .therapy: Image("loop-therapy").resizable().scaledToFit().frame(width: 34, height: 34)
        case .daySets: LoopSymbol("calendar.badge.clock", HomePalette.basal)
        case .history: LoopSymbol("clock.arrow.circlepath", .accentColor)
        case .pump:
            if let name = DeviceStatusSnapshot.current.pumpKind.imageName {
                Image(name).resizable().scaledToFit()
            } else {
                LoopSymbol("cross.vial.fill", HomePalette.insulin)
            }
        case .cgm:
            if let name = DeviceStatusSnapshot.current.sensorKind.imageName {
                Image(name).resizable().scaledToFit()
            } else {
                LoopSymbol("sensor.tag.radiowaves.forward.fill", .green)
            }
        case .favorites: Image("loop-favorite-foods").renderingMode(.template).resizable().scaledToFit().frame(width: 34, height: 30).foregroundStyle(HomePalette.carbs)
        case .highWatch: LoopSymbol("chart.line.uptrend.xyaxis", HomePalette.insulin)
        case .aboutWalter: LoopSymbol("sparkles", .purple)
        }
    }

    /// The screen a pushed row opens.
    @ViewBuilder
    var destination: some View {
        switch self {
        case .alerts: LoopAlertsSettingsView()
        case .therapy: TherapySettingsView()
        case .daySets: LoopDaySetsView()
        case .history: LoopSettingsHistoryView()
        case .favorites: FavoriteFoodsView()
        case .highWatch: EveningWatchRemoteSettingsView()
        case .pump, .cgm, .aboutWalter: EmptyView()
        }
    }

    /// The rows there is something behind right now, grouped as in Loop's Settings.
    static func groups(remoteSetUp: Bool, hasDaySets: Bool) -> [(header: String?, items: [LoopSettingsItem])] {
        let snapshot = DeviceStatusSnapshot.current
        var configuration: [LoopSettingsItem] = []
        var features: [LoopSettingsItem] = [.favorites]
        if remoteSetUp {
            configuration = hasDaySets ? [.therapy, .daySets, .history] : [.therapy, .history]
            features.append(.highWatch)
        }
        features.append(.aboutWalter)
        var devices: [LoopSettingsItem] = []
        if snapshot.pod != nil || snapshot.reservoirText != nil { devices.append(.pump) }
        if snapshot.sensor != nil { devices.append(.cgm) }

        var groups: [(header: String?, items: [LoopSettingsItem])] = [(nil, [.alerts])]
        if !configuration.isEmpty { groups.append(("Konfigurasjon", configuration)) }
        if !devices.isEmpty { groups.append((nil, devices)) }
        groups.append((nil, features))
        return groups
    }
}

/// One row of the Loop part: pushed, or opened over the page.
struct LoopSettingsRow: View {
    let item: LoopSettingsItem
    @Binding var sheet: LoopSettingsSheet?

    var body: some View {
        if let target = item.sheet {
            Button {
                sheet = target
            } label: {
                HStack {
                    LoopStyleRow(title: item.title, detail: item.detail) { item.icon }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        } else {
            NavigationLink {
                item.destination
            } label: {
                LoopStyleRow(title: item.title, detail: item.detail) { item.icon }
            }
        }
    }
}

/// The Loop part of the settings page: sections of a list.
struct LoopSettingsPart: View {
    @Binding var sheet: LoopSettingsSheet?
    @StateObject private var remote = RemoteSettingsViewModel()
    @ObservedObject private var insight = LoopInsightStore.shared

    private var hasDaySets: Bool {
        insight.document?.insight.dayProfiles?.canEditSets == true
    }

    var body: some View {
        Section {
            TimelineView(.periodic(from: .now, by: 30)) { context in
                LoopResponseRow(now: context.date)
            }
        } header: {
            SettingsPartHeader(title: "Loop", caption: "Walters telefon. Det du endrer her, sendes til Loop.")
        }

        ForEach(Array(LoopSettingsItem.groups(remoteSetUp: remote.loopAPNSSetup, hasDaySets: hasDaySets).enumerated()), id: \.offset) { _, group in
            Section {
                ForEach(group.items) { item in
                    LoopSettingsRow(item: item, sheet: $sheet)
                }
            } header: {
                if let header = group.header {
                    Text(header)
                }
            }
        }

        if !remote.loopAPNSSetup {
            Section {
                NavigationLink(value: SettingsRoute.remote) {
                    LoopStyleRow(title: "Sett opp fjernstyring", detail: "Trengs for å endre innstillinger i Loop herfra") {
                        LoopSymbol("antenna.radiowaves.left.and.right", .orange)
                    }
                }
            }
        }
    }
}

/// The screens Loop's part opens over the page.
struct LoopSettingsSheetView: View {
    let sheet: LoopSettingsSheet

    var body: some View {
        switch sheet {
        case .pump:
            NavigationStack {
                if let infoManager = MainViewController.shared?.infoManager {
                    PodDetailView(infoManager: infoManager)
                } else {
                    Text("Åpne Hjem først, så hentes pumpen.").foregroundStyle(.secondary).padding()
                }
            }
        case .cgm:
            NavigationStack { SensorDetailView() }
        case .aboutWalter:
            AboutWalterSheet()
        }
    }
}

/// «Om Walter» is the memory Kompass keeps in Nightscout. It is read before it is shown, so that
/// what is written here is added to the newest version and never laid over it.
private struct AboutWalterSheet: View {
    @ObservedObject private var store = KompassFollow.store
    @State private var ready = false

    var body: some View {
        Group {
            if ready {
                KompassAboutView(store: store)
            } else {
                ProgressView()
            }
        }
        .task {
            await store.refreshMemory()
            ready = true
        }
    }
}

/// The two sets of settings (kindergarten and home): what is in each is changed from here.
struct LoopDaySetsView: View {
    @ObservedObject private var insight = LoopInsightStore.shared
    @State private var editing: DaySetTarget?

    private var sets: LoopInsightDayProfiles? {
        guard let sets = insight.document?.insight.dayProfiles, sets.canEditSets else { return nil }
        return sets
    }

    var body: some View {
        List {
            if let sets {
                Section {
                    ForEach(["kindergarten", "home"], id: \.self) { kind in
                        if let set = sets.set(kind) {
                            Button {
                                editing = DaySetTarget(kind: kind, isActive: sets.active == kind, set: set, dayStartHour: sets.dayStartHour ?? 6, dayEndHour: sets.dayEndHour ?? 17)
                            } label: {
                                HStack {
                                    Text(verbatim: LoopInsightDayProfiles.name(kind))
                                    Spacer()
                                    if sets.active == kind {
                                        Text("i bruk").font(.footnote).foregroundStyle(.secondary)
                                    }
                                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                } footer: {
                    Text("Settene er ulike mellom kl. \(sets.dayStartHour ?? 6) og \(sets.dayEndHour ?? 17). Resten av døgnet er felles og endres under Terapiinnstillinger. Loop bytter sett selv etter ukedagen.")
                }
            } else {
                Text("Loop har ikke delt innstillingssettene ennå.").foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Innstillingssett")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editing) { target in
            TherapySettingsView(daySet: target)
        }
        .task { await insight.refresh() }
    }
}

/// How LoopFollow's own settings are told apart on the page, as Loop does with a line under each.
extension SettingsRoute {
    var detail: String {
        switch self {
        case .nightscout: return "Adresse og tilgang"
        case .dexcom: return "Dexcom Share som reserve"
        case .remote: return "Nøkler, grenser og Apple Watch"
        case .apn: return "Push-nøkkel fra Apple"
        case .alarmSettings: return "Lyd, demping, dag og natt"
        case .general: return "Utseende, skjerm og tale"
        case .graph: return "Linjer, prognose og høyde"
        case .infoDisplay: return "Tallene under grafen"
        case .units: return "mmol/L, tid i mål og statistikk"
        case .tabSettings: return "Velg hva som ligger i menyen nederst"
        case .backgroundRefresh: return "Holder appen oppdatert i bakgrunnen"
        #if !targetEnvironment(macCatalyst)
            case .liveActivity: return "Låseskjerm og Dynamic Island"
        #endif
        case .calendar: return "Blodsukker i kalenderen"
        case .contact: return "Blodsukker som kontaktbilde"
        case .importExport: return "Flytt innstillinger med QR-kode"
        case .advanced: return "Nedlasting og logging"
        case .settings, .aggregatedStats: return ""
        }
    }

    var tint: Color {
        switch self {
        case .nightscout, .dexcom, .remote, .apn: return HomePalette.basal
        case .alarmSettings: return .red
        case .general, .graph, .infoDisplay, .units, .tabSettings: return HomePalette.prediction
        default: return .gray
        }
    }

    /// LoopFollow's own settings, grouped by what they are about.
    static func ownSections(nightscoutConfigured: Bool) -> [(header: String, routes: [SettingsRoute])] {
        var connection: [SettingsRoute] = [.nightscout, .dexcom]
        if nightscoutConfigured { connection.append(.remote) }
        connection.append(.apn)

        var look: [SettingsRoute] = [.general, .graph]
        if nightscoutConfigured { look.append(.infoDisplay) }
        look += [.units, .tabSettings]

        var app: [SettingsRoute] = [.backgroundRefresh]
        #if !targetEnvironment(macCatalyst)
            app.append(.liveActivity)
        #endif
        app += [.calendar, .contact, .importExport, .advanced]

        return [
            ("Tilkobling", connection),
            ("Alarmer på denne telefonen", [.alarmSettings]),
            ("Utseende", look),
            ("App", app),
        ]
    }
}
