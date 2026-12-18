// LoopFollow
// MoreMenuView.swift

import SwiftUI
import UIKit

struct MoreMenuView: View {
    @State private var pendingRoute: MenuRoute?
    @State private var latestVersion: String?
    @State private var versionTint: Color = .secondary
    @State private var alertTitle = ""
    @State private var alertMessage = ""
    @State private var showAlert = false
    @State private var currentVersion: String = AppVersionManager().version()
    @State private var searchText = ""
    @ObservedObject private var nightscoutURL = Storage.shared.url
    @ObservedObject private var insight = LoopInsightStore.shared
    @StateObject private var remote = RemoteSettingsViewModel()
    /// What the Loop part shows over the page: the pump, the sensor, «Om Walter».
    @State private var loopSheet: LoopSettingsSheet?

    private var isSearching: Bool {
        !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        List {
            if isSearching {
                searchResultsSection
            } else {
                menuContent
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Innstillinger")
        .navigationBarTitleDisplayMode(.large)
        .searchable(text: $searchText, prompt: "Search")
        // On the list, not on a section: an alert or sheet on a section does not come up.
        .sheet(item: $loopSheet) { LoopSettingsSheetView(sheet: $0) }
        .overlay {
            if isSearching, filteredSearchItems.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.largeTitle)
                        .foregroundColor(.secondary)
                    Text("No Results")
                        .font(.headline)
                    Text("No matches for “\(searchText)”.")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal)
            }
        }
        .task {
            await insight.refresh()
            await fetchVersionInfo()
        }
        .alert(alertTitle, isPresented: $showAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(alertMessage)
        }
        .navigationDestination(for: SettingsRoute.self) { $0.destination }
        .navigationDestination(
            isPresented: Binding(
                get: { pendingRoute != nil },
                set: { if !$0 { pendingRoute = nil } }
            )
        ) {
            if let route = pendingRoute {
                route.destination
            }
        }
    }

    // MARK: - Menu content

    /// One page in two parts (Julia, 18 December 2026): first what is Loop's and is sent to his
    /// phone, built like Loop's own Settings; then what is only about LoopFollow on this phone.
    @ViewBuilder
    private var menuContent: some View {
        LoopSettingsPart(sheet: $loopSheet)

        let own = SettingsRoute.ownSections(nightscoutConfigured: !nightscoutURL.value.isEmpty)
        ForEach(Array(own.enumerated()), id: \.offset) { index, section in
            Section {
                ForEach(section.routes) { route in
                    NavigationLink(value: route) {
                        LoopStyleRow(title: route.title, detail: route.detail) {
                            LoopSymbol(route.icon, route.tint)
                        }
                    }
                }
            } header: {
                if index == 0 {
                    SettingsPartHeader(title: "LoopFollow", caption: "Bare denne telefonen. Ingenting her endrer noe hos Walter.", section: section.header)
                } else {
                    Text(section.header)
                }
            }
        }

        // The screens that are not in the bar at the bottom.
        let hidden = TabItem.featureOrder.filter { !Storage.shared.orderedTabBarItems().prefix(4).contains($0) }
        if !hidden.isEmpty {
            Section("Flere skjermer") {
                ForEach(hidden) { item in
                    FullRowButton(showsChevron: true) {
                        selectFeature(item)
                    } label: {
                        LoopStyleRow(title: item.displayName) {
                            item.barIcon.foregroundStyle(item.barTint)
                        }
                    }
                }
            }
        }

        // Logging
        Section("Logging") {
            FullRowButton(showsChevron: true) { pendingRoute = .log } label: {
                Label("View Log", systemImage: "doc.text.magnifyingglass")
            }

            FullRowButton { shareLogs() } label: {
                Label("Share Logs", systemImage: "square.and.arrow.up")
            }
        }

        // Support & Community
        Section("Support & Community") {
            ForEach(MoreMenuView.supportLinks, id: \.url) { link in
                Link(destination: link.url) {
                    HStack {
                        Label(link.title, systemImage: link.icon)
                        Spacer()
                        Image(systemName: "arrow.up.right.square")
                            .foregroundStyle(.tertiary)
                    }
                }
            }
        }

        // Build Information
        Section("Build Information") {
            buildInfoRow(title: String(localized: "Version"), value: currentVersion, color: versionTint)
            buildInfoRow(title: String(localized: "Latest version"), value: latestVersion ?? String(localized: "Fetching…"), color: .secondary)

            let build = BuildDetails.default
            if !(build.isMacApp() || build.isSimulatorBuild()) {
                buildInfoRow(
                    title: build.expirationHeaderString,
                    value: dateTimeUtils.formattedDate(from: build.calculateExpirationDate()),
                    color: .secondary
                )
            }

            buildInfoRow(title: String(localized: "Built"), value: dateTimeUtils.formattedDate(from: build.buildDate()), color: .secondary)
            buildInfoRow(title: String(localized: "Branch"), value: build.branchAndSha, color: .secondary)
        }
    }

    private func selectFeature(_ item: TabItem) {
        let tabs = Storage.shared.orderedTabBarItems()
        if let tabIndex = tabs.firstIndex(of: item) {
            Observable.shared.selectedTabIndex.value = tabIndex
        } else {
            pendingRoute = MenuRoute(item)
        }
    }

    // MARK: - Search

    /// External Support & Community links, shared by the menu and search so their
    /// titles live in one place.
    private static let supportLinks: [(title: String, icon: String, url: URL)] = [
        (String(localized: "LoopFollow Docs"), "book", URL(string: "https://loopfollowdocs.org/")!),
        ("Loop and Learn Discord", "bubble.left.and.bubble.right", URL(string: "https://discord.gg/KQgk3gzuYU")!),
        (String(localized: "LoopFollow Facebook Group"), "person.2.fill", URL(string: "https://www.facebook.com/groups/loopfollowlnl")!),
    ]

    /// The searchable universe, assembled from the same sources that render the
    /// menu — the Settings routes, the tab features, and the static rows — so it
    /// never needs to be kept in sync by hand.
    private var searchItems: [MenuSearchItem] {
        var items: [MenuSearchItem] = []
        let hasDaySets = insight.document?.insight.dayProfiles?.canEditSets == true
        for group in LoopSettingsItem.groups(remoteSetUp: remote.loopAPNSSetup, hasDaySets: hasDaySets) {
            for item in group.items {
                items.append(MenuSearchItem(title: item.title, icon: item.symbol, keywords: item.keywords, kind: .loop(item), subtitle: "Loop → " + item.detail))
            }
        }

        let settingsSections = SettingsRoute.ownSections(nightscoutConfigured: !nightscoutURL.value.isEmpty)

        for (_, routes) in settingsSections {
            for route in routes {
                items.append(MenuSearchItem(title: route.title, icon: route.icon, keywords: route.keywords, kind: .settings(route)))
            }
        }

        for item in TabItem.featureOrder {
            items.append(MenuSearchItem(title: item.displayName, icon: item.icon, keywords: [], kind: .feature(item)))
        }

        items.append(MenuSearchItem(title: String(localized: "View Log"), icon: "doc.text.magnifyingglass", keywords: ["logging"], kind: .viewLog))
        items.append(MenuSearchItem(title: String(localized: "Share Logs"), icon: "square.and.arrow.up", keywords: ["logging"], kind: .shareLogs))

        for link in MoreMenuView.supportLinks {
            items.append(MenuSearchItem(title: link.title, icon: link.icon, keywords: ["support", "community"], kind: .link(link.url)))
        }

        // Bottom-level settings inside each sub-screen. A hit opens the screen
        // that contains the setting. Appended last so screen- and feature-level
        // matches rank above individual settings.
        for (_, routes) in settingsSections {
            for route in routes {
                for leaf in route.leaves {
                    items.append(MenuSearchItem(
                        title: leaf.title,
                        icon: route.icon,
                        keywords: leaf.keywords,
                        kind: .settings(route),
                        subtitle: String(localized: "Settings → \(route.title)")
                    ))
                }
            }
        }

        return items
    }

    private var filteredSearchItems: [MenuSearchItem] {
        searchItems.filter(matches)
    }

    private func matches(_ item: MenuSearchItem) -> Bool {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return true }
        return item.title.localizedCaseInsensitiveContains(query)
            || item.keywords.contains { $0.localizedCaseInsensitiveContains(query) }
    }

    @ViewBuilder
    private var searchResultsSection: some View {
        Section {
            ForEach(filteredSearchItems) { item in
                searchRow(for: item)
            }
        }
    }

    @ViewBuilder
    private func searchRow(for item: MenuSearchItem) -> some View {
        switch item.kind {
        case let .loop(loopItem):
            LoopSettingsRow(item: loopItem, sheet: $loopSheet)
        case let .settings(route):
            NavigationRow(title: item.title, subtitle: item.subtitle, icon: item.icon, value: route)
        case let .feature(feature):
            FullRowButton(showsChevron: true) { selectFeature(feature) } label: {
                Label(item.title, systemImage: item.icon)
            }
        case .viewLog:
            FullRowButton(showsChevron: true) { pendingRoute = .log } label: {
                Label(item.title, systemImage: item.icon)
            }
        case .shareLogs:
            FullRowButton { shareLogs() } label: {
                Label(item.title, systemImage: item.icon)
            }
        case let .link(url):
            Link(destination: url) {
                HStack {
                    Label(item.title, systemImage: item.icon)
                    Spacer()
                    Image(systemName: "arrow.up.right.square")
                        .foregroundStyle(.tertiary)
                }
            }
        }
    }

    // MARK: - Helpers

    private func buildInfoRow(title: String, value: String, color: Color) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value)
                .foregroundStyle(color)
        }
    }

    private func shareLogs() {
        let files = LogManager.shared.logFilesForTodayAndYesterday()
        guard !files.isEmpty else {
            alertTitle = String(localized: "No Logs Available")
            alertMessage = String(localized: "There are no logs to share.")
            showAlert = true
            return
        }

        let noticeView = ShareLogNoticeView(
            onCancel: {
                UIApplication.shared.topMost?.dismiss(animated: true)
            },
            onShare: { noticeText in
                let presenter = UIApplication.shared.topMost
                presenter?.dismiss(animated: true) {
                    presentLogShareSheet(noticeText: noticeText, logFiles: files)
                }
            }
        )
        let host = UIHostingController(rootView: noticeView)
        host.overrideUserInterfaceStyle = Storage.shared.appearanceMode.value.userInterfaceStyle
        host.modalPresentationStyle = .formSheet
        UIApplication.shared.topMost?.present(host, animated: true)
    }

    private func presentLogShareSheet(noticeText: String, logFiles: [URL]) {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd_HHmm"
        let timestamp = formatter.string(from: Date())

        var files = logFiles
        if let noticeURL = writeShareNoticeFile(text: noticeText, timestamp: timestamp) {
            files.insert(noticeURL, at: 0)
        }

        DispatchQueue.global(qos: .userInitiated).async {
            let items: [Any]
            do {
                items = try [LogArchiver.zip(files: files, archiveName: "LoopFollow Logs \(timestamp)")]
            } catch {
                LogManager.shared.log(category: .general, message: "Failed to zip log files, sharing them uncompressed: \(error)")
                items = files
            }
            DispatchQueue.main.async {
                let avc = UIActivityViewController(activityItems: items, applicationActivities: nil)
                UIApplication.shared.topMost?.present(avc, animated: true)
            }
        }
    }

    private func writeShareNoticeFile(text: String, timestamp: String) -> URL? {
        let version = AppVersionManager().version()
        let branchAndSha = BuildDetails.default.branchAndSha

        let body = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "(no description provided)"
            : text

        let contents = """
        LoopFollow Log Share Notice
        Date: \(ISO8601DateFormatter().string(from: Date()))
        App version: \(version) (\(branchAndSha))

        User description:
        \(body)
        """

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("ShareNotice_\(timestamp).txt")
        do {
            try contents.write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            LogManager.shared.log(category: .general, message: "Failed to write share notice file: \(error)")
            return nil
        }
    }

    private func fetchVersionInfo() async {
        let mgr = AppVersionManager()
        let (latest, newer, blacklisted) = await mgr.checkForNewVersionAsync()
        latestVersion = latest ?? String(localized: "Unknown")

        versionTint = blacklisted ? .red
            : newer ? .orange
            : latest == currentVersion ? .green
            : .secondary
    }
}

// MARK: – Search model

/// A single searchable menu entry. Assembled from the menu's existing data
/// sources (see `MoreMenuView.searchItems`); `kind` carries how tapping it
/// should behave so results reuse the same navigation as the live rows.
private struct MenuSearchItem: Identifiable {
    let title: String
    let icon: String
    let keywords: [String]
    let kind: Kind
    var subtitle: String? = nil

    enum Kind {
        case loop(LoopSettingsItem)
        case settings(SettingsRoute)
        case feature(TabItem)
        case viewLog
        case shareLogs
        case link(URL)
    }

    var id: String {
        // Leaf settings share their screen's route, so the title is part of
        // the identity.
        switch kind {
        case let .loop(item): return "loop.\(item.rawValue)"
        case let .settings(route): return "settings.\(route).\(title)"
        case let .feature(item): return "feature.\(item.rawValue)"
        case .viewLog: return "viewLog"
        case .shareLogs: return "shareLogs"
        case let .link(url): return "link.\(url.absoluteString)"
        }
    }
}

// MARK: – Full-row tappable button

private struct FullRowButton<Label: View>: View {
    var showsChevron: Bool = false
    let action: () -> Void
    @ViewBuilder let label: () -> Label

    var body: some View {
        Button(action: action) {
            HStack {
                label()
                Spacer(minLength: 0)
                if showsChevron {
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: – Menu routing

enum MenuRoute: Hashable {
    case home
    case alarms
    case remote
    case nightscout
    case snoozer
    case treatments
    case stats
    case insight
    case log

    init(_ item: TabItem) {
        switch item {
        case .home: self = .home
        case .alarms: self = .alarms
        case .remote: self = .remote
        case .nightscout: self = .nightscout
        case .snoozer: self = .snoozer
        case .treatments: self = .treatments
        case .stats: self = .stats
        case .insight: self = .insight
        }
    }

    @ViewBuilder
    var destination: some View {
        switch self {
        case .home: HomeContentView(isModal: true)
        case .alarms: AlarmsContainerView(embedsInNavigationStack: false)
        case .remote: RemoteContentView(embedsInNavigationStack: false)
        case .nightscout: NightscoutContentView()
        case .snoozer: SnoozerView()
        case .treatments: TreatmentsView()
        case .stats: AggregatedStatsContentView(mainViewController: MainViewController.shared)
        case .insight: KompassView(store: KompassFollow.store, more: AnyView(KompassFollow.More())).navigationTitle(Kompass.name).navigationBarTitleDisplayMode(.inline)
        case .log: LogView()
        }
    }
}
