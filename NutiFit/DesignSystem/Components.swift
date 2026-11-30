import SwiftUI

/// Rounded "Apple Health" style card.
struct Card<Content: View>: View {
    var title: String?
    var systemImage: String?
    var tint: Color = .accentColor
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let title {
                Label(title, systemImage: systemImage ?? "circle")
                    .labelStyle(CardTitleLabelStyle(tint: tint, showsIcon: systemImage != nil))
            }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Theme.spacing)
        .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
    }
}

private struct CardTitleLabelStyle: LabelStyle {
    var tint: Color
    var showsIcon: Bool

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            if showsIcon { configuration.icon.foregroundStyle(tint) }
            configuration.title.foregroundStyle(tint)
        }
        .font(.subheadline.weight(.semibold))
    }
}

/// Circular progress. `progress == nil` (no target) draws only the track.
struct ProgressRing: View {
    var progress: Double?
    var color: Color
    var lineWidth: CGFloat = 12

    var body: some View {
        ZStack {
            Circle().stroke(color.opacity(0.18), lineWidth: lineWidth)
            if let progress {
                Circle()
                    .trim(from: 0, to: min(max(progress, 0), 1))
                    .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                if progress > 1 {
                    // Second lap shown lighter so values above the target stay visible.
                    Circle()
                        .trim(from: 0, to: min(progress - 1, 1))
                        .stroke(color.opacity(0.5), style: StrokeStyle(lineWidth: lineWidth / 2, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
            }
        }
        .animation(.easeOut(duration: 0.4), value: progress)
    }
}

/// Horizontal bar: logged vs. the user's target. Purely descriptive.
struct NutrientProgressRow: View {
    var nutrient: Nutrient
    var consumed: Double
    var target: Double?

    private var progress: TargetProgress { TargetProgress(consumed: consumed, target: target) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Label(nutrient.longLabel, systemImage: nutrient.systemImage)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(nutrient.color)
                Spacer()
                Text(valueText)
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(nutrient.color.opacity(0.15))
                    Capsule()
                        .fill(nutrient.color)
                        .frame(width: proxy.size.width * min(max(progress.fraction ?? 0, 0), 1))
                }
            }
            .frame(height: 8)
            .animation(.easeOut(duration: 0.35), value: consumed)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(nutrient.longLabel)
        .accessibilityValue(valueText)
    }

    private var valueText: String {
        if let target = progress.target {
            return "\(nutrient.format(consumed, withUnit: false)) / \(nutrient.format(target))"
        }
        return nutrient.format(consumed)
    }
}

/// Complete / Estimated / Partial / Manual badge.
struct NutritionStatusBadge: View {
    var status: NutritionStatus
    var isManual = false

    var body: some View {
        Label(isManual ? "Manual" : status.label, systemImage: isManual ? "hand.point.up.left.fill" : status.systemImage)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .foregroundStyle(isManual ? Color.blue : status.color)
            .background((isManual ? Color.blue : status.color).opacity(0.12), in: Capsule())
            .accessibilityLabel(isManual ? "Nutrition values entered manually" : "Nutrition \(status.label)")
    }
}

/// Compact "kcal · P · C · F" line.
struct MacroLine: View {
    var macros: Macros?
    var compact = false

    var body: some View {
        if let macros {
            HStack(spacing: compact ? 8 : 12) {
                Text(Nutrient.energy.format(macros.energyKcal))
                    .fontWeight(.semibold)
                    .foregroundStyle(Nutrient.energy.color)
                ForEach(Nutrient.macros) { nutrient in
                    Text("\(String(nutrient.label.prefix(1))) \(nutrient.format(nutrient.value(in: macros)))")
                        .foregroundStyle(.secondary)
                }
            }
            .font(compact ? .caption : .subheadline)
            .monospacedDigit()
            .accessibilityElement(children: .combine)
        } else {
            Text("No nutrition data")
                .font(compact ? .caption : .subheadline)
                .foregroundStyle(.secondary)
        }
    }
}

/// Grid with the four values, used in recipe detail and editors.
struct MacroGrid: View {
    var macros: Macros
    var caption: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let caption {
                Text(caption).font(.caption).foregroundStyle(.secondary)
            }
            HStack(spacing: 0) {
                ForEach(Nutrient.allCases) { nutrient in
                    VStack(spacing: 2) {
                        Text(nutrient.format(nutrient.value(in: macros), withUnit: false))
                            .font(.title3.weight(.semibold).monospacedDigit())
                            .foregroundStyle(nutrient.color)
                        Text(nutrient == .energy ? "kcal" : "\(nutrient.label) g")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

/// Decimal input bound to an optional number (empty = not set).
///
/// Backed by a String and parsed on every keystroke: `TextField(value:format:)` only
/// writes on commit, and the decimal keypad has no Return key. Values are clamped to
/// 0…1,000,000 (nutrition amounts are never negative) and use the device locale's
/// decimal separator.
struct DecimalField: View {
    var title: String
    @Binding var value: Double?
    var unit: String?
    var prompt: String = "—"
    /// Focus the field (and show the keypad) as soon as it appears.
    var autoFocus = false
    @State private var text = ""
    @FocusState private var isFocused: Bool

    private static let style = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0...2)).grouping(.never)

    private static func parse(_ text: String) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, let parsed = try? style.parseStrategy.parse(trimmed), parsed.isFinite else { return nil }
        return min(max(parsed, 0), 1_000_000)
    }

    var body: some View {
        LabeledContent {
            HStack(spacing: 4) {
                TextField(title, text: $text, prompt: Text(prompt))
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 120)
                    .focused($isFocused)
                    .onChange(of: text) { _, newText in
                        if newText.trimmingCharacters(in: .whitespaces).isEmpty {
                            value = nil
                        } else if let parsed = Self.parse(newText) {
                            value = parsed
                        }
                    }
                if let unit {
                    Text(unit).foregroundStyle(.secondary)
                }
            }
        } label: {
            Text(title)
        }
        .onAppear {
            text = value.map { $0.formatted(Self.style) } ?? ""
            if autoFocus {
                // Sheets finish their presentation animation before accepting focus.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { isFocused = true }
            }
        }
        .onChange(of: value) { _, newValue in
            // External changes (quick-value chips, "Use These Values") refresh the text,
            // but typing "1." must not be reformatted to "1" while the user types.
            if Self.parse(text) != newValue {
                text = newValue.map { $0.formatted(Self.style) } ?? ""
            }
        }
    }
}

/// Integer input bound to an optional Int (same live-update behaviour as `DecimalField`).
struct IntegerField: View {
    var title: String
    @Binding var value: Int?
    var unit: String?
    @State private var text = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        LabeledContent {
            HStack(spacing: 4) {
                TextField(title, text: $text, prompt: Text("—"))
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 120)
                    .focused($isFocused)
                    .onChange(of: text) { _, newText in
                        let digits = newText.filter(\.isNumber)
                        if digits.isEmpty {
                            value = nil
                        } else if let parsed = Int(digits.prefix(6)) {
                            value = parsed
                        }
                    }
                if let unit { Text(unit).foregroundStyle(.secondary) }
            }
        } label: {
            Text(title)
        }
        .onAppear { text = value.map(String.init) ?? "" }
        .onChange(of: value) { _, newValue in
            if !isFocused { text = newValue.map(String.init) ?? "" }
        }
    }
}

/// Four nutrition inputs (kcal, protein, carbs, fat).
struct MacroInputFields: View {
    @Binding var energy: Double?
    @Binding var protein: Double?
    @Binding var carbohydrates: Double?
    @Binding var fat: Double?

    var body: some View {
        DecimalField(title: "Calories", value: $energy, unit: "kcal")
        DecimalField(title: "Protein", value: $protein, unit: "g")
        DecimalField(title: "Carbohydrates", value: $carbohydrates, unit: "g")
        DecimalField(title: "Fat", value: $fat, unit: "g")
    }
}

/// Selectable chip used for categories and filters.
struct Chip: View {
    var title: String
    var systemImage: String?
    var isSelected: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let systemImage { Image(systemName: systemImage) }
                Text(title)
            }
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .foregroundStyle(isSelected ? Color.white : Color.primary)
            .background(isSelected ? Color.accentColor : Color(.tertiarySystemFill), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Orange marker for fields an import could not find.
struct MissingFieldNote: View {
    var text = "Not found in the source — please complete"

    var body: some View {
        Label(text, systemImage: "questionmark.circle.fill")
            .font(.caption)
            .foregroundStyle(.orange)
    }
}

/// Small explanatory footnote about targets (never advice).
struct TargetsDisclaimer: View {
    var body: some View {
        Text("Targets are reference values you entered. NutiFit doesn’t calculate, recommend or change them, and they aren’t medical advice.")
            .font(.footnote)
            .foregroundStyle(.secondary)
    }
}

/// Wraps content that flows in rows (tags, chips).
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, maxX: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > width, x > 0 {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            maxX = max(maxX, x - spacing)
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: min(maxX, width), height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX, x > bounds.minX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
