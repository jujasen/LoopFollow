// LoopFollow
// LoopSettingsHistoryStore.swift

import Foundation

/// Loop's settings history as last read from Nightscout. It comes with the food collection that
/// Loop's alert state is read from (`LoopAlertStore.refresh`), and is kept for when Nightscout
/// can't be reached.
@MainActor
final class LoopSettingsHistoryStore: ObservableObject {
    static let shared = LoopSettingsHistoryStore()

    @Published private(set) var history: LoopSettingsHistory?
    @Published private(set) var fetchedAt: Date?
    /// Nightscout answered and Loop has no history there (an older Loop).
    @Published private(set) var documentMissing = false

    private let defaults: UserDefaults
    private static let cacheKey = "loopSettingsHistoryDocument"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.cacheKey),
           let raw = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        {
            history = LoopSettingsHistory(document: raw)
        }
    }

    /// The food collection as just read.
    func ingest(foods: [[String: Any]]) {
        fetchedAt = Date()
        let docs = foods.filter { $0["type"] as? String == LoopAlertNightscout.settingsHistoryType }
        guard let raw = docs.first(where: { ($0["_id"] as? String) == LoopSettingsHistory.documentID }) ?? docs.first,
              let found = LoopSettingsHistory(document: raw)
        else {
            documentMissing = true
            history = nil
            defaults.removeObject(forKey: Self.cacheKey)
            return
        }
        documentMissing = false
        if found != history { history = found }
        if let data = try? JSONSerialization.data(withJSONObject: raw) {
            defaults.set(data, forKey: Self.cacheKey)
        }
    }

    func refresh() async {
        await LoopAlertStore.shared.refresh(force: true)
    }
}
