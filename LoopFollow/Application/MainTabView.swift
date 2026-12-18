// LoopFollow
// MainTabView.swift

import SwiftUI

struct MainTabView: View {
    @ObservedObject private var selectedTab = Observable.shared.selectedTabIndex
    @ObservedObject private var appearanceMode = Storage.shared.appearanceMode
    @ObservedObject private var homePosition = Storage.shared.homePosition
    @ObservedObject private var alarmsPosition = Storage.shared.alarmsPosition
    @ObservedObject private var remotePosition = Storage.shared.remotePosition
    @ObservedObject private var nightscoutPosition = Storage.shared.nightscoutPosition
    @ObservedObject private var snoozerPosition = Storage.shared.snoozerPosition
    @ObservedObject private var statisticsPosition = Storage.shared.statisticsPosition
    @ObservedObject private var treatmentsPosition = Storage.shared.treatmentsPosition
    @ObservedObject private var activeBanner = Observable.shared.activeBanner
    @ObservedObject private var currentAlarm = Observable.shared.currentAlarm
    @ObservedObject private var alarms = Storage.shared.alarms
    @ObservedObject private var aiSuggestions = AIBolusSuggestionStore.shared

    @State private var showTelemetryConsent = false
    /// The bar is taken away while the keyboard is up, or it would ride on top of it.
    @State private var keyboardShown = false
    @State private var showOnboarding = false

    private var orderedItems: [TabItem] {
        Storage.shared.orderedTabBarItems()
    }

    var body: some View {
        // The banner sits in a VStack above the TabView (rather than a
        // .safeAreaInset) so the UIKit-hosted Home content is physically
        // pushed down too — safe-area changes don't propagate into
        // UIViewControllerRepresentable.
        VStack(spacing: 0) {
            if let message = activeBanner.value {
                AppBannerView(message: message)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
            if let alarm = alarmForCard {
                ActiveAlarmCard(alarm: alarm)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
            tabView
            // Like the banner, the bar is laid out under the tabs (not as a safe-area inset), so
            // the UIKit-hosted Home ends where the bar begins.
            if !keyboardShown {
                LoopStyleTabBar(items: Array(orderedItems.prefix(4)), selection: $selectedTab.value)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in keyboardShown = true }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in keyboardShown = false }
        .animation(.easeInOut(duration: 0.25), value: activeBanner.value)
        .animation(.easeInOut(duration: 0.25), value: currentAlarm.value)
        .sheet(item: $aiSuggestions.reviewing) { suggestion in
            // The normal bolus screen, filled in with the suggestion; confirm and one-time code as always.
            LoopAPNSBolusView(prefilledUnits: suggestion.units) {
                // Sent: Loop closes the suggestion when the bolus comes, so it is only hidden here.
                AIBolusSuggestionStore.shared.hide(suggestion)
                if suggestion.isEveningWatch {
                    AlarmManager.shared.eveningWatchSent()
                }
            }
        }
    }

    /// The sounding alarm, unless the Snoozer tab — which has its own controls — is on screen.
    /// The evening watch is left out on Home too: its suggestion card there has the same buttons.
    private var alarmForCard: Alarm? {
        guard let id = currentAlarm.value,
              let alarm = alarms.value.first(where: { $0.id == id })
        else { return nil }
        let items = orderedItems
        let index = selectedTab.value
        if index >= 0, index < items.count {
            if items[index] == .snoozer { return nil }
            if items[index] == .home, alarm.type == .eveningWatch { return nil }
        }
        return alarm
    }

    private var tabView: some View {
        TabView(selection: $selectedTab.value) {
            ForEach(Array(orderedItems.prefix(4).enumerated()), id: \.element) { index, item in
                tabContent(for: item)
                    // The system's bar is hidden: `LoopStyleTabBar` is the one that shows.
                    .toolbar(.hidden, for: .tabBar)
                    .tabItem {
                        Label(item.displayName, systemImage: item.icon)
                    }
                    .tag(index)
            }

            NavigationStack {
                MoreMenuView()
            }
            .toolbar(.hidden, for: .tabBar)
            .tabItem {
                Label("Settings", systemImage: "gearshape")
            }
            .tag(LoopStyleTabBar.settingsIndex)
        }
        .preferredColorScheme(appearanceMode.value.colorScheme)
        .onAppear {
            // Start the data pipeline as soon as the UI appears, independent of
            // tab layout. Without this, a user who moves Home into the Menu would
            // have no MainViewController — and therefore no data fetching, alarms,
            // or background audio — until they manually opened Home. Tying it to
            // onAppear (not app launch) keeps it off the BG-only refresh path.
            MainViewController.bootstrap()

            // Show the first-run onboarding once for everyone. Returning users
            // get a prominent Skip on the welcome screen. The telemetry consent
            // prompt is deferred until onboarding is dismissed so the two never
            // appear on top of one another.
            if !Storage.shared.hasCompletedOnboarding.value {
                Observable.shared.isOnboardingActive.value = true
                showOnboarding = true
            } else {
                runPostOnboardingPrompts()
            }
        }
        .fullScreenCover(isPresented: $showOnboarding, onDismiss: {
            Observable.shared.isOnboardingActive.value = false

            // Covers both finishing and skipping onboarding — the telemetry and
            // notification steps live inside the flow, so anyone who skips still
            // needs these handled here.
            runPostOnboardingPrompts()
        }) {
            OnboardingContainerView(onClose: { showOnboarding = false })
        }
        .sheet(isPresented: $showTelemetryConsent, onDismiss: {
            // Ask for notifications only once telemetry is resolved, so the system
            // prompt never stacks on top of the consent sheet.
            requestNotificationsIfAlarmsEnabled()
        }) {
            // User must explicitly choose — no swipe-to-dismiss.
            TelemetryConsentView()
                .interactiveDismissDisabled(true)
        }
    }

    /// Runs after onboarding closes, whether it was completed or skipped. Telemetry
    /// consent and notification permission both live inside the onboarding flow, so
    /// a skip would otherwise bypass them. Telemetry consent goes first (as a
    /// sheet); the notification request follows on its dismissal so the two never
    /// appear at once. When the user completed the flow these are already decided,
    /// so both calls are no-ops.
    private func runPostOnboardingPrompts() {
        if !Storage.shared.telemetryConsentDecisionMade.value {
            showTelemetryConsent = true // notifications requested on its dismiss
        } else {
            requestNotificationsIfAlarmsEnabled()
        }
    }

    /// Deferred-permission policy: only ask for notifications once there's an
    /// enabled alarm that needs them. Safe to call repeatedly — it's a no-op once
    /// the status is determined.
    private func requestNotificationsIfAlarmsEnabled() {
        if Storage.shared.alarms.value.contains(where: { $0.isEnabled }) {
            NotificationAuthorization.requestIfNeeded()
        }
    }

    @ViewBuilder
    private func tabContent(for item: TabItem) -> some View {
        switch item {
        case .home:
            HomeContentView()
        case .alarms:
            AlarmsContainerView()
        case .remote:
            RemoteContentView()
        case .nightscout:
            NightscoutContentView()
        case .snoozer:
            SnoozerView()
        case .treatments:
            TreatmentsView()
        case .stats:
            NavigationStack {
                AggregatedStatsContentView(mainViewController: MainViewController.shared)
            }
        case .insight:
            // Since 18 December 2026: Kompass, the insight made again as one assessment by one AI.
            KompassScreen(store: KompassFollow.store, more: AnyView(KompassFollow.More()))
        }
    }
}
