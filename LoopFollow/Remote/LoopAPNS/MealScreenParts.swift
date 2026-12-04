// LoopFollow
// MealScreenParts.swift

import SwiftUI
import UIKit

// The pieces of the meal screen, made to look like Loop's carb screen.

/// The meal's carbs, large and centred: the one number on the screen that matters most.
/// A favorite or an AI answer fills it in.
struct BigCarbField: View {
    @Binding var quantity: Double?
    let label: String
    /// Owned by the screen, so it can bring the whole card above the keyboard.
    var isFocused: FocusState<Bool>.Binding

    @State private var text = ""

    private static let numberFont = Font.system(size: 52, weight: .bold, design: .rounded)

    private let formatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.maximumIntegerDigits = 3
        formatter.maximumFractionDigits = 1
        return formatter
    }()

    private var unitLabel: some View {
        Text("g", tableName: "MealBolus", comment: "Grams after the carb field")
            .font(.title2.weight(.semibold))
            .foregroundColor(.secondary)
    }

    var body: some View {
        VStack(spacing: 0) {
            // The field spans the card, so a tap near the number lands in it (a tap anywhere
            // else puts the keyboard away). The unit is drawn over it, right after the number,
            // with the number kept in the middle.
            TextField("0", text: $text)
                .keyboardType(.decimalPad)
                .focused(isFocused)
                .font(Self.numberFont)
                .multilineTextAlignment(.center)
                .monospacedDigit()
                .frame(maxWidth: .infinity)
                .overlay(
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        unitLabel.hidden()
                        Text(text.isEmpty ? "0" : text)
                            .font(Self.numberFont)
                            .monospacedDigit()
                            .hidden()
                        unitLabel
                    }
                    .allowsHitTesting(false)
                )

            Text(label)
                .font(.footnote)
                .foregroundColor(.secondary)
        }
        .accessibilityElement(children: .combine)
        .onChange(of: text) { _, newValue in
            let trimmed = String(newValue.prefix(5))
            if trimmed != newValue {
                text = trimmed
                return
            }
            let parsed = formatter.number(from: trimmed)?.doubleValue
            if parsed != quantity {
                quantity = parsed
            }
        }
        .onChange(of: quantity) { _, newValue in
            guard formatter.number(from: text)?.doubleValue != newValue else { return }
            text = newValue.flatMap { formatter.string(from: NSNumber(value: $0)) } ?? ""
        }
        .onAppear {
            text = quantity.flatMap { formatter.string(from: NSNumber(value: $0)) } ?? ""
        }
    }
}

/// The time or the absorption under the amount: a button that opens its setting under it.
struct MealDetailButton: View {
    let systemImage: String
    let text: String
    let isOpen: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: systemImage)
                Text(text)
                    .monospacedDigit()
                Image(systemName: "chevron.down")
                    .font(.caption2.weight(.semibold))
                    .rotationEffect(.degrees(isOpen ? 180 : 0))
                    .foregroundColor(.secondary)
            }
            .font(.body.weight(.medium))
            .foregroundColor(isOpen ? .accentColor : .primary)
            .frame(maxWidth: .infinity, minHeight: 40)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(isOpen ? Color.accentColor.opacity(0.14) : Color(.tertiarySystemFill))
            )
        }
        .buttonStyle(.plain)
    }
}

/// The meal's emoji, or a face with a plus when it has none.
struct MealEmojiButtonLabel: View {
    let emoji: String

    var body: some View {
        Group {
            if emoji.isEmpty {
                Image(systemName: "face.smiling")
                    .font(.title3)
                    .foregroundColor(.secondary)
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: "plus.circle.fill")
                            .font(.caption2)
                            .foregroundColor(.accentColor)
                            .background(Circle().fill(Color(.systemBackground)))
                            .offset(x: 5, y: 4)
                    }
            } else {
                Text(emoji)
                    .font(.title2)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
        }
        .frame(width: 60, height: 44)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(.tertiarySystemFill))
        )
    }
}

/// A favorite food as a small tile: the emoji, the name under it and the carbs under that.
/// A chosen one is tinted, with a check in its corner.
struct FavoriteFoodTile: View {
    let food: StoredFavoriteFood
    let detail: String
    let isSelected: Bool

    private let tint = Color.green

    var body: some View {
        VStack(spacing: 2) {
            if food.foodType.isEmpty {
                Image(systemName: "fork.knife")
                    .font(.footnote)
                    .foregroundColor(tint)
                    .frame(height: 24)
            } else {
                Text(food.foodType)
                    .font(.system(size: 20))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .frame(height: 24)
            }

            Text(food.name)
                .font(.caption.weight(.semibold))
                .foregroundColor(.primary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.85)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 0)

            HStack(spacing: 2) {
                Text(detail)
                if food.hasMultiplePortions, !isSelected {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .bold))
                }
            }
            .font(.caption2)
            .foregroundColor(isSelected ? tint : .secondary)
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(isSelected ? tint.opacity(0.16) : Color(.tertiarySystemFill))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(isSelected ? tint : .clear, lineWidth: 1.5)
        )
        .overlay(alignment: .topTrailing) {
            if isSelected {
                Image(systemName: "checkmark.circle.fill")
                    .font(.caption)
                    .foregroundColor(tint)
                    .padding(4)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

/// Every food and drink emoji, in groups, to choose the meal's emoji from.
struct FoodEmojiPicker: View {
    @Environment(\.dismiss) private var dismiss

    let selected: String
    let onPick: (String) -> Void

    static let groups: [(title: String, emojis: [String])] = [
        (String(localized: "Fruit and vegetables", table: "MealBolus", comment: "Group of fruit and vegetable emojis in the meal emoji picker"),
         ["🍎", "🍏", "🍐", "🍊", "🍋", "🍌", "🍉", "🍇", "🍓", "🫐", "🍈", "🍒", "🍑", "🥭", "🍍", "🥥", "🥝", "🍅", "🍆", "🥑", "🥦", "🥬", "🥒", "🌶️", "🫑", "🌽", "🥕", "🫒", "🧄", "🧅", "🥔", "🍠", "🫛", "🥜", "🫘", "🌰"]),
        (String(localized: "Bread and breakfast", table: "MealBolus", comment: "Group of bread and breakfast emojis in the meal emoji picker"),
         ["🍞", "🥐", "🥖", "🫓", "🥨", "🥯", "🥞", "🧇", "🥣", "🧀", "🥚", "🍳", "🧈", "🥓", "🍯"]),
        (String(localized: "Dinner", table: "MealBolus", comment: "Group of dinner emojis in the meal emoji picker"),
         ["🍝", "🍕", "🍔", "🍟", "🌭", "🥪", "🌮", "🌯", "🫔", "🥙", "🧆", "🥗", "🥘", "🫕", "🍲", "🍛", "🍜", "🍚", "🍙", "🍘", "🍣", "🍱", "🥟", "🍤", "🍗", "🍖", "🥩", "🐟", "🥫"]),
        (String(localized: "Snacks and sweets", table: "MealBolus", comment: "Group of snack and sweet emojis in the meal emoji picker"),
         ["🍪", "🍫", "🍬", "🍭", "🍩", "🧁", "🍰", "🎂", "🥧", "🍮", "🍦", "🍨", "🍧", "🍿", "🥠", "🍡", "🥮"]),
        (String(localized: "Drinks", table: "MealBolus", comment: "Group of drink emojis in the meal emoji picker"),
         ["🥛", "🍼", "🧃", "🥤", "🧋", "☕️", "🍵", "🫖", "🧉", "💧"]),
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    ForEach(Self.groups, id: \.title) { group in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(group.title)
                                .font(.footnote.weight(.semibold))
                                .foregroundColor(.secondary)
                                .textCase(.uppercase)

                            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 6), spacing: 6) {
                                ForEach(group.emojis, id: \.self) { emoji in
                                    Button {
                                        onPick(emoji)
                                    } label: {
                                        Text(emoji)
                                            .font(.system(size: 30))
                                            .frame(maxWidth: .infinity, minHeight: 50)
                                            .background(
                                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                    .fill(emoji == selected ? Color.accentColor.opacity(0.18) : Color.clear)
                                            )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
                .padding()
            }
            .navigationTitle(String(localized: "Choose an emoji", table: "MealBolus", comment: "Title of the meal emoji picker"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !selected.isEmpty {
                    ToolbarItem(placement: .navigationBarLeading) {
                        Button(String(localized: "No emoji", table: "MealBolus", comment: "Button in the meal emoji picker removing the emoji")) {
                            onPick("")
                        }
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(String(localized: "Cancel", table: "MealBolus")) {
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// Puts the keyboard away when the screen is tapped anywhere but a text field. Buttons and
/// rows still get their tap: the recognizer sits on the window and cancels nothing.
struct KeyboardDismissOnTapOutside: UIViewRepresentable {
    static func dismissKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    func makeUIView(context _: Context) -> InstallerView { InstallerView() }
    func updateUIView(_: InstallerView, context _: Context) {}

    static func dismantleUIView(_ uiView: InstallerView, coordinator _: ()) {
        uiView.removeRecognizer()
    }

    final class InstallerView: UIView, UIGestureRecognizerDelegate {
        private var recognizer: UITapGestureRecognizer?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            removeRecognizer()
            guard let window else { return }
            let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
            tap.cancelsTouchesInView = false
            tap.delegate = self
            window.addGestureRecognizer(tap)
            recognizer = tap
        }

        func removeRecognizer() {
            if let recognizer {
                recognizer.view?.removeGestureRecognizer(recognizer)
            }
            recognizer = nil
        }

        @objc private func tapped() {
            KeyboardDismissOnTapOutside.dismissKeyboard()
        }

        func gestureRecognizer(_: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            var view = touch.view
            while let current = view {
                if current is UITextField || current is UITextView { return false }
                view = current.superview
            }
            return true
        }

        func gestureRecognizer(_: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith _: UIGestureRecognizer) -> Bool {
            true
        }
    }
}
