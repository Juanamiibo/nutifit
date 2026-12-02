import SwiftUI
import NutriFitCore
import NutriFitData

/// Calories and macronutrients of a day, in the style of a Health summary.
/// (Goals and progress are added with the profile goals.)
struct DaySummaryCard: View {
    let summary: DaySummary

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("\(NutritionFormat.roundedKcal(summary.total.energyKcal))")
                    .font(.system(size: 40, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .accessibilityIdentifier("dayTotalKcal")
                Text("kcal")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 0) {
                macro("Protein", summary.total.protein, .blue)
                macro("Carbs", summary.total.carbohydrates, .orange)
                macro("Fat", summary.total.fat, .pink)
            }
            if summary.hasPartialData {
                Label("Includes recipes with missing ingredient data: real values are higher.", systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.orange)
            } else if summary.hasEstimatedData {
                Label("Some amounts use average weights.", systemImage: "info.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }

    private func macro(_ name: String, _ grams: Double, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name)
                .font(.caption.weight(.semibold))
                .foregroundStyle(color)
            Text(NutritionFormat.grams(grams))
                .font(.headline)
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// One diary entry: name, amount and calories.
struct DiaryEntryRow: View {
    let entry: DiaryEntry

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.name)
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                if let amount = entry.amountText {
                    Text(amount)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text("\(entry.status == .estimated ? "≈ " : "")\(NutritionFormat.kcal(entry.nutrients.energyKcal))")
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                if entry.status == .partial {
                    Text("Partial")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
        }
    }
}
