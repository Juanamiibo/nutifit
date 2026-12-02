import SwiftUI
import NutriFitCore
import NutriFitData

/// Calories and macronutrients of a day, in the style of a Health summary, with
/// progress towards the profile's own targets when they are set.
struct DaySummaryCard: View {
    let summary: DaySummary
    var targets: NutritionTargets = .none

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                if let goal = targets.energyKcal {
                    ProgressRing(fraction: summary.total.energyKcal / goal)
                        .frame(width: 64, height: 64)
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("\(NutritionFormat.roundedKcal(summary.total.energyKcal))")
                            .font(.system(size: 40, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .accessibilityIdentifier("dayTotalKcal")
                        Text("kcal")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    if let goal = targets.energyKcal {
                        Text("\(NutritionFormat.kcal(max(goal - summary.total.energyKcal, 0))) left of \(NutritionFormat.kcal(goal))")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("kcalLeft")
                    }
                }
            }
            HStack(alignment: .top, spacing: 10) {
                macro("Protein", summary.total.protein, targets.protein, .blue)
                macro("Carbs", summary.total.carbohydrates, targets.carbohydrates, .orange)
                macro("Fat", summary.total.fat, targets.fat, .pink)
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

    private func macro(_ name: String, _ grams: Double, _ target: Double?, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(name)
                .font(.caption.weight(.semibold))
                .foregroundStyle(color)
            Text(NutritionFormat.grams(grams))
                .font(.headline)
                .monospacedDigit()
            if let target {
                ProgressView(value: min(grams / target, 1))
                    .tint(color)
                Text("of \(NutritionFormat.grams(target))")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Circular progress towards the calorie target (capped at a full ring).
struct ProgressRing: View {
    let fraction: Double

    var body: some View {
        ZStack {
            Circle().stroke(Color.secondary.opacity(0.2), lineWidth: 9)
            Circle()
                .trim(from: 0, to: min(max(fraction, 0), 1))
                .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .padding(4.5)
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
