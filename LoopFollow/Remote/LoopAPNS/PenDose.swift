// LoopFollow
// PenDose.swift

import HealthKit
import SwiftUI

/// Insulin given by pen (or syringe), logged in Loop from here.
///
/// When the pod may not be delivering, insulin is given by pen. Loop must know of it, or it counts
/// too little active insulin and gives the same insulin again through the pod. Loop only writes the
/// dose down; nothing goes through the pump.
///
/// Contract with Loop (NightscoutService `PenDoseRemoteNotification`); change both together:
/// `pen-dose` is the units and `pen-dose-time` when it was given (ISO 8601), with the usual
/// `otp`, `sent-at`, `expiration` and `entered-by`. Loop accepts up to the maximum bolus, given in the
/// last six hours, and puts it in its log of doses given by hand (`DoseGuard`) as source `pen`.
enum PenDose {
    static let unitsKey = "pen-dose"
    static let timeKey = "pen-dose-time"
    /// Loop refuses a pen dose given longer ago than this.
    static let maxAge: TimeInterval = 6 * 60 * 60

    static func payload(units: Double, givenAt: Date, otp: String, now: Date, format: (Date) -> String) -> [String: Any] {
        [
            unitsKey: units,
            timeKey: format(min(givenAt, now)),
            "otp": otp,
            "remote-address": "LoopFollow",
            "entered-by": "LoopFollow",
            "notes": "Pen insulin logged via LoopFollow",
            "sent-at": format(now),
            "expiration": format(now.addingTimeInterval(5 * 60)),
            "alert": "Pen insulin: \(String(format: "%.2f", units)) U",
        ]
    }
}

/// The row on the bolus screen that opens `PenDoseView`.
struct PenDoseRow: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: "syringe")
                    .font(.title3)
                    .foregroundColor(.orange)
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Gave insulin with a pen?", tableName: "MealBolus")
                        .foregroundColor(.primary)
                    Text("Log it in Loop, so Loop counts it and does not give it again.", tableName: "MealBolus")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundColor(Color(.tertiaryLabel))
            }
            .padding(.vertical, 4)
        }
        .buttonStyle(.plain)
    }
}

struct PenDoseView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var amount = HKQuantity(unit: .internationalUnit(), doubleValue: 0)
    @State private var givenAt = Date()
    @State private var isSending = false
    @State private var alert: PenDoseAlert?
    @FocusState private var amountFocused: Bool

    private enum PenDoseAlert: Identifiable {
        case sent(String)
        case error(String)

        var id: String {
            switch self {
            case let .sent(message), let .error(message): return message
            }
        }
    }

    private var units: Double { amount.doubleValue(for: .internationalUnit()) }

    private var isTOTPBlocked: Bool {
        TOTPService.shared.isTOTPBlocked(qrCodeURL: Storage.shared.loopAPNSQrCodeURL.value)
    }

    var body: some View {
        NavigationView {
            Form {
                Section {
                    BigAmountRow(
                        label: String(localized: "Insulin from pen", table: "MealBolus"),
                        labelWeight: .semibold,
                        quantity: $amount,
                        unit: .internationalUnit(),
                        unitText: String(localized: "U", table: "MealBolus", comment: "Insulin unit after the bolus field"),
                        color: .systemOrange,
                        maxLength: 5,
                        minValue: HKQuantity(unit: .internationalUnit(), doubleValue: 0.05),
                        maxValue: Storage.shared.maxBolus.value,
                        isFocused: $amountFocused,
                        onValidationError: { alert = .error($0) }
                    )
                    DatePicker(
                        String(localized: "Given at", table: "MealBolus", comment: "Pen insulin: when it was given"),
                        selection: $givenAt,
                        in: Date().addingTimeInterval(-PenDose.maxAge) ... Date(),
                        displayedComponents: .hourAndMinute
                    )
                } footer: {
                    Text("Loop only writes it down and counts it as active insulin. Nothing is given through the pod.", tableName: "MealBolus")
                }

                if isTOTPBlocked {
                    TOTPBlockedSection()
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button(action: authenticateAndSend) {
                    if isSending {
                        ProgressView().frame(maxWidth: .infinity)
                    } else {
                        Text("Log in Loop", tableName: "MealBolus")
                            .frame(maxWidth: .infinity)
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(.orange)
                .controlSize(.large)
                .disabled(units <= 0 || isSending || isTOTPBlocked)
                .padding(.horizontal)
                .padding(.vertical, 8)
                .background(.bar)
            }
            .navigationTitle(Text("Insulin from pen", tableName: "MealBolus"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "Cancel", table: "MealBolus")) { dismiss() }
                }
            }
            .alert(item: $alert) { alert in
                switch alert {
                case let .sent(message):
                    return Alert(title: Text("Command Sent"), message: Text(message), dismissButton: .default(Text("OK")) { dismiss() })
                case let .error(message):
                    return Alert(title: Text("Error"), message: Text(message), dismissButton: .default(Text("OK")))
                }
            }
        }
    }

    private func authenticateAndSend() {
        amountFocused = false
        let reason = String(
            format: String(localized: "Confirm your identity to log %@ U from pen in Loop.", table: "MealBolus", comment: "Face ID reason (1: units)"),
            Localizer.formatToLocalizedString(units, maxFractionDigits: 2, minFractionDigits: 0)
        )
        AuthService.authenticate(reason: reason) { result in
            DispatchQueue.main.async {
                switch result {
                case .success:
                    send()
                case let .unavailable(message):
                    alert = .error(message)
                case .failed:
                    alert = .error(String(localized: "Authentication failed"))
                case .canceled:
                    break
                }
            }
        }
    }

    private func send() {
        guard let otp = TOTPGenerator.extractOTPFromURL(Storage.shared.loopAPNSQrCodeURL.value) else {
            alert = .error(String(localized: "Invalid QR code URL. Please re-scan the QR code in settings."))
            return
        }
        isSending = true
        let sentUnits = units
        LoopAPNSService().sendPenDose(units: sentUnits, givenAt: givenAt, otp: otp) { success, message in
            DispatchQueue.main.async {
                isSending = false
                if success {
                    TOTPService.shared.markTOTPAsUsed(qrCodeURL: Storage.shared.loopAPNSQrCodeURL.value)
                    alert = .sent(String(localized: "Loop writes the pen insulin down within 5 minutes and counts it as active insulin. The card on the main screen shows when it is done.", table: "MealBolus"))
                } else {
                    alert = .error(message ?? String(localized: "Could not send it to Loop. Log the pen insulin on the phone with Loop instead.", table: "MealBolus"))
                }
            }
        }
    }
}
