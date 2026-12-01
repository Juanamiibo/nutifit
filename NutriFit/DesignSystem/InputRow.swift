import SwiftUI

/// A form row with a label on the left and a right-aligned number field with its unit.
struct InputRow: View {
    let title: String
    let unit: String
    @Binding var text: String
    var keyboard: UIKeyboardType = .decimalPad
    var identifier: String?

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 4) {
                TextField("–", text: $text)
                    .keyboardType(keyboard)
                    .multilineTextAlignment(.trailing)
                    .accessibilityIdentifier(identifier ?? title)
                Text(unit)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
