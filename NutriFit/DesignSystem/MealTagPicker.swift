import SwiftUI
import NutriFitCore

/// Four toggle chips (Breakfast, Lunch, Snack, Dinner); any number can be on.
struct MealTagPicker: View {
    @Binding var selection: Set<MealType>

    var body: some View {
        HStack(spacing: 6) {
            ForEach(MealType.allCases) { meal in
                let isOn = selection.contains(meal)
                Button {
                    if isOn { selection.remove(meal) } else { selection.insert(meal) }
                } label: {
                    Text(meal.displayName)
                        .font(.footnote.weight(.medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .foregroundStyle(isOn ? Color.white : Color.primary)
                        .background(Capsule().fill(isOn ? Color.accentColor : Color(.tertiarySystemFill)))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("mealTag-\(meal.rawValue)")
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
    }
}
