// LoopFollow
// LoopStyleTabBar.swift

import SwiftUI

// The bar at the bottom, drawn like the one in Loop (Julia, 18 December 2026): pictures only,
// each in its own colour, and Loop's own pictures where Loop has the same button. The screens
// behind are the same tabs as before; the system's tab bar is hidden and this one is shown.

extension TabItem {
    /// The colour of the screen's picture in the bar, as Loop colours its buttons.
    var barTint: Color {
        switch self {
        case .home: return Color(red: 0.26, green: 0.68, blue: 0.96)
        case .alarms: return .red
        case .remote: return HomePalette.carbs
        case .nightscout: return .teal
        case .snoozer: return .indigo
        case .treatments: return HomePalette.insulin
        case .stats: return .mint
        case .insight: return .purple
        }
    }

    /// The screen's picture in the bar.
    var barIcon: TabBarIcon {
        switch self {
        case .home: return TabBarIcon(symbol: "house.fill")
        case .alarms: return TabBarIcon(symbol: "bell.fill")
        // Loop's «Add Meal» picture: meal and bolus are sent from this screen.
        case .remote: return TabBarIcon(asset: "loop-carbs")
        case .nightscout: return TabBarIcon(symbol: "globe")
        case .snoozer: return TabBarIcon(symbol: "moon.zzz.fill")
        case .treatments: return TabBarIcon(symbol: "cross.case.fill")
        case .stats: return TabBarIcon(symbol: "chart.bar.fill")
        case .insight: return TabBarIcon(symbol: "safari")
        }
    }
}

/// A picture in the bar: one of Loop's own, or an SF Symbol at the same size.
struct TabBarIcon: View {
    var asset: String?
    var symbol: String?

    init(asset: String) { self.asset = asset }
    init(symbol: String) { self.symbol = symbol }

    var body: some View {
        Group {
            if let asset {
                Image(asset).renderingMode(.template).resizable().scaledToFit()
            } else {
                Image(systemName: symbol ?? "circle").font(.system(size: 24, weight: .medium))
            }
        }
        .frame(width: 30, height: 30)
    }
}

struct LoopStyleTabBar: View {
    /// The screens chosen for the bar, at most four; settings is always last.
    let items: [TabItem]
    @Binding var selection: Int

    /// The index the settings page has among the tabs.
    static let settingsIndex = 4

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element) { index, item in
                button(index: index, name: item.displayName, tint: item.barTint) { item.barIcon }
            }
            button(index: Self.settingsIndex, name: String(localized: "Settings"), tint: Color(.secondaryLabel)) {
                TabBarIcon(asset: "loop-settings")
            }
        }
        .padding(.horizontal, 6)
        .frame(height: 52)
        .background(.bar, ignoresSafeAreaEdges: .bottom)
        .overlay(alignment: .top) { Divider() }
    }

    private func button(index: Int, name: String, tint: Color, @ViewBuilder icon: () -> TabBarIcon) -> some View {
        let selected = selection == index
        return Button {
            selection = index
        } label: {
            icon()
                .foregroundStyle(tint)
                .frame(width: 58, height: 40)
                .background(Capsule().fill(tint.opacity(selected ? 0.18 : 0)))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }
}
