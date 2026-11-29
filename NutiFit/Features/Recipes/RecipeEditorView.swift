import SwiftUI
import SwiftData

/// Create / edit / review-import screen. Every import ends here and nothing is
/// saved until the user taps Save (requirement 6.6).
struct RecipeEditorView: View {
    enum Mode {
        case create
        case edit(Recipe)
        case review(RecipeDraft)
    }

    private struct IngredientTarget: Identifiable {
        let id = UUID()
        let index: Int?
        let ingredient: RecipeIngredient
    }

    let mode: Mode
    let profile: Profile
    /// Called with `true` when saved, `false` when cancelled (import flow).
    var onFinished: ((Bool) -> Void)?

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(SharedLibraryService.self) private var sync
    @Environment(ErrorCenter.self) private var errors
    @State private var content: RecipeContent
    @State private var original: RecipeContent
    @State private var ingredientTarget: IngredientTarget?
    @State private var duplicates: [DuplicateCandidate] = []
    @State private var confirmDiscard = false
    @FocusState private var focusedStep: Int?

    private let missingAtImport: Set<RecipeField>
    private let sourceNutrition: SourceNutrition?
    private let notices: [String]

    init(mode: Mode, profile: Profile, onFinished: ((Bool) -> Void)? = nil) {
        self.mode = mode
        self.profile = profile
        self.onFinished = onFinished
        let initial: RecipeContent
        switch mode {
        case .create:
            initial = RecipeContent(servings: 1, source: RecipeSource(platform: .manual))
            missingAtImport = []
            sourceNutrition = nil
            notices = []
        case .edit(let recipe):
            initial = recipe.content
            missingAtImport = []
            sourceNutrition = nil
            notices = []
        case .review(let draft):
            initial = draft.content
            missingAtImport = draft.missingFields
            sourceNutrition = draft.sourceNutrition
            notices = draft.notices
        }
        _content = State(initialValue: initial)
        _original = State(initialValue: initial)
    }

    private var isReview: Bool {
        if case .review = mode { return true }
        return false
    }

    private var title: String {
        switch mode {
        case .create: return "New Recipe"
        case .edit: return "Edit Recipe"
        case .review: return "Review Import"
        }
    }

    private func isMissing(_ field: RecipeField) -> Bool {
        missingAtImport.contains(field) && RecipeDraft.missingFields(in: content).contains(field)
    }

    var body: some View {
        let nutrition = NutritionEngine.effective(content)
        let calculated = NutritionEngine.calculate(content)

        NavigationStack {
            Form {
                if isReview { reviewHeader }
                basicsSection
                detailsSection
                categoriesSection
                ingredientsSection(calculated)
                stepsSection
                nutritionSection(nutrition, calculated: calculated)
                sourceSection
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        if content != original || isReview { confirmDiscard = true } else { finish(saved: false) }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }.fontWeight(.semibold)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { hideKeyboard() }
                }
            }
            .interactiveDismissDisabled(content != original || isReview)
            .confirmationDialog(isReview ? "Discard this import?" : "Discard changes?", isPresented: $confirmDiscard, titleVisibility: .visible) {
                Button(isReview ? "Discard Import" : "Discard Changes", role: .destructive) { finish(saved: false) }
                Button("Keep Editing", role: .cancel) {}
            }
            .sheet(item: $ingredientTarget) { target in
                IngredientEditorView(ingredient: target.ingredient, isNew: target.index == nil) { updated in
                    if let index = target.index, content.ingredients.indices.contains(index) {
                        content.ingredients[index] = updated
                    } else {
                        content.ingredients.append(updated)
                    }
                }
            }
            .sheet(isPresented: Binding(get: { !duplicates.isEmpty }, set: { if !$0 { duplicates = [] } })) {
                DuplicateWarningView(candidates: duplicates, isImport: isReview) {
                    duplicates = []
                    save(skipDuplicateCheck: true)
                } onCancel: {
                    duplicates = []
                    if isReview { finish(saved: false) }
                }
            }
            .errorAlert(errors)
        }
    }

    // MARK: Sections

    private var reviewHeader: some View {
        Section {
            Label("Check everything before saving. Fields marked in orange weren’t found in the source.", systemImage: "checklist")
                .font(.subheadline)
            ForEach(notices, id: \.self) { notice in
                Label(notice, systemImage: "info.circle").font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private var basicsSection: some View {
        Section("Recipe") {
            VStack(alignment: .leading, spacing: 4) {
                TextField("Name", text: $content.title)
                    .font(.headline)
                if isMissing(.title) { MissingFieldNote() }
            }
            VStack(alignment: .leading, spacing: 4) {
                TextField("Description", text: $content.summary, axis: .vertical)
                    .lineLimit(2...6)
                if isMissing(.description) { MissingFieldNote(text: "No description found (optional)") }
            }
        }
    }

    private var detailsSection: some View {
        Section {
            DecimalField(title: "Servings", value: $content.servings, unit: nil)
            if isMissing(.servings) { MissingFieldNote() }
            IntegerField(title: "Preparation time", value: $content.prepMinutes, unit: "min")
            if isMissing(.prepTime) { MissingFieldNote(text: "Not found in the source (optional)") }
            DecimalField(title: "Cooked weight", value: $content.totalWeightGrams, unit: "g", prompt: "Optional")
        } header: {
            Text("Details")
        } footer: {
            Text("Weigh the finished dish to log portions in grams.")
        }
    }

    private var categoriesSection: some View {
        Section("Categories & Meal Type") {
            FlowLayout(spacing: 8) {
                ForEach(RecipeCategory.allCases) { category in
                    Chip(title: category.label, systemImage: category.systemImage, isSelected: content.categories.contains(category)) {
                        toggle(category, in: &content.categories)
                    }
                }
            }
            .padding(.vertical, 4)
            FlowLayout(spacing: 8) {
                ForEach(MealType.allCases) { meal in
                    Chip(title: meal.label, systemImage: meal.systemImage, isSelected: content.mealTypes.contains(meal)) {
                        toggle(meal, in: &content.mealTypes)
                    }
                }
            }
            .padding(.vertical, 4)
        }
    }

    private func ingredientsSection(_ calculated: RecipeNutrition) -> some View {
        Section {
            if isMissing(.ingredients) { MissingFieldNote(text: "No ingredients found — add them below") }
            ForEach(Array(content.ingredients.enumerated()), id: \.element.id) { index, ingredient in
                Button {
                    ingredientTarget = IngredientTarget(index: index, ingredient: ingredient)
                } label: {
                    IngredientRow(ingredient: ingredient, evaluation: calculated.evaluations.first { $0.id == ingredient.id })
                }
                .buttonStyle(.plain)
            }
            .onDelete { content.ingredients.remove(atOffsets: $0) }
            .onMove { content.ingredients.move(fromOffsets: $0, toOffset: $1) }
            Button {
                ingredientTarget = IngredientTarget(index: nil, ingredient: RecipeIngredient(name: ""))
            } label: {
                Label("Add Ingredient", systemImage: "plus.circle.fill")
            }
        } header: {
            Text("Ingredients")
        } footer: {
            Text("Tap an ingredient to set its amount and choose the matching food (raw or cooked). Ambiguous matches are never chosen automatically.")
        }
    }

    private var stepsSection: some View {
        Section {
            if isMissing(.steps) { MissingFieldNote(text: "No preparation steps found") }
            ForEach(content.steps.indices, id: \.self) { index in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text("\(index + 1).").foregroundStyle(.secondary).monospacedDigit()
                    TextField("Step", text: Binding(
                        get: { content.steps.indices.contains(index) ? content.steps[index] : "" },
                        set: { if content.steps.indices.contains(index) { content.steps[index] = $0 } }
                    ), axis: .vertical)
                    .focused($focusedStep, equals: index)
                }
            }
            .onDelete { content.steps.remove(atOffsets: $0) }
            .onMove { content.steps.move(fromOffsets: $0, toOffset: $1) }
            Button {
                content.steps.append("")
                focusedStep = content.steps.count - 1
            } label: {
                Label("Add Step", systemImage: "plus.circle.fill")
            }
        } header: {
            Text("Preparation")
        }
    }

    private func nutritionSection(_ nutrition: RecipeNutrition, calculated: RecipeNutrition) -> some View {
        Section {
            HStack {
                Text("Per serving")
                Spacer()
                NutritionStatusBadge(status: nutrition.status, isManual: nutrition.isManual)
            }
            if let perServing = nutrition.perServing {
                MacroGrid(macros: perServing)
            } else {
                Text("Enter the number of servings to see values per serving.").foregroundStyle(.secondary)
            }

            Toggle("Enter values manually", isOn: manualModeBinding(calculated: calculated))
            if nutrition.isManual {
                MacroInputFields(
                    energy: manualValue(\.energyKcal),
                    protein: manualValue(\.protein),
                    carbohydrates: manualValue(\.carbohydrates),
                    fat: manualValue(\.fat)
                )
                if let perServing = calculated.perServing {
                    LabeledContent("Calculated from ingredients") {
                        MacroLine(macros: perServing, compact: true)
                    }
                    Button("Recalculate from Ingredients") {
                        content.nutritionMode = .calculated
                    }
                }
            } else {
                ForEach(calculated.ingredientsNeedingReview) { evaluation in
                    Label("\(evaluation.name): \(evaluation.issue?.message ?? "needs review")", systemImage: "exclamationmark.circle.fill")
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
                if !calculated.estimatedIngredients.isEmpty {
                    Label("Estimated: \(calculated.estimatedIngredients.map(\.name).joined(separator: ", "))", systemImage: NutritionStatus.estimated.systemImage)
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }
            }

            if let sourceNutrition, !sourceNutrition.isEmpty {
                sourceNutritionOffer(sourceNutrition)
            }
        } header: {
            Text("Nutrition")
        } footer: {
            Text(nutrition.isManual
                 ? "Manual values are kept when you edit ingredients, until you choose Recalculate."
                 : nutrition.status.explanation)
        }
    }

    @ViewBuilder
    private func sourceNutritionOffer(_ values: SourceNutrition) -> some View {
        let parts: [String?] = [
            values.energyKcal.map { Nutrient.energy.format($0) },
            values.protein.map { "Protein " + Nutrient.protein.format($0) },
            values.carbohydrates.map { "Carbs " + Nutrient.carbohydrates.format($0) },
            values.fat.map { "Fat " + Nutrient.fat.format($0) }
        ]
        VStack(alignment: .leading, spacing: 6) {
            Text("The source lists per serving:").font(.subheadline.weight(.medium))
            Text(parts.compactMap { $0 }.joined(separator: " · "))
            .font(.footnote)
            .foregroundStyle(.secondary)
            if let complete = values.complete {
                Button("Use These Values") {
                    content.nutritionMode = .manual(
                        perServing: complete,
                        source: NutritionSource(kind: .recipeSource, reference: content.source.url, detail: "Values published by the recipe source")
                    )
                }
            } else {
                Text("Some values are missing, so they can’t be used as a complete set.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var sourceSection: some View {
        Section {
            LabeledContent("Origin", value: content.source.platform.label)
            TextField("Link", text: Binding(
                get: { content.source.url ?? "" },
                set: { content.source.url = $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 }
            ))
            .keyboardType(.URL)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            TextField("Site, channel or document", text: Binding(
                get: { content.source.name ?? "" },
                set: { content.source.name = $0.isEmpty ? nil : $0 }
            ))
            TextField("Author", text: Binding(
                get: { content.source.author ?? "" },
                set: { content.source.author = $0.isEmpty ? nil : $0 }
            ))
        } header: {
            Text("Original Source")
        }
    }

    // MARK: Bindings

    private func manualModeBinding(calculated: RecipeNutrition) -> Binding<Bool> {
        Binding(
            get: { content.nutritionMode.isManual },
            set: { manual in
                if manual {
                    // Start from the calculated values so the user only adjusts what they know.
                    content.nutritionMode = .manual(perServing: calculated.perServing ?? .zero, source: .userEntered)
                } else {
                    content.nutritionMode = .calculated
                }
            }
        )
    }

    private func manualValue(_ keyPath: WritableKeyPath<Macros, Double>) -> Binding<Double?> {
        Binding(
            get: {
                if case .manual(let macros, _) = content.nutritionMode { return macros[keyPath: keyPath] }
                return nil
            },
            set: { newValue in
                guard case .manual(var macros, _) = content.nutritionMode else { return }
                macros[keyPath: keyPath] = max(0, newValue ?? 0)
                content.nutritionMode = .manual(perServing: macros, source: .userEntered)
            }
        )
    }

    private func toggle<T: Equatable>(_ value: T, in array: inout [T]) {
        if let index = array.firstIndex(of: value) { array.remove(at: index) } else { array.append(value) }
    }

    // MARK: Saving

    private func save(skipDuplicateCheck: Bool = false) {
        var cleaned = content
        cleaned.title = cleaned.title.trimmingCharacters(in: .whitespacesAndNewlines)
        cleaned.steps = cleaned.steps.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        cleaned.ingredients = cleaned.ingredients.filter { !$0.name.trimmingCharacters(in: .whitespaces).isEmpty }
        if let first = cleaned.validationErrors.first {
            errors.report(AppError.validation(first))
            return
        }
        let repository = RecipeRepository(context: context, sync: sync)

        if !skipDuplicateCheck {
            let excludedID: UUID? = {
                if case .edit(let recipe) = mode { return recipe.id }
                return nil
            }()
            if excludedID == nil {
                let candidates = repository.duplicateCandidates(for: cleaned)
                if !candidates.isEmpty {
                    duplicates = candidates
                    return
                }
            }
        }

        let saved = errors.attempt("Save recipe") {
            switch mode {
            case .edit(let recipe):
                try repository.update(recipe, with: cleaned)
            case .create, .review:
                _ = try repository.create(cleaned)
            }
        }
        if saved { finish(saved: true) }
    }

    private func finish(saved: Bool) {
        onFinished?(saved)
        dismiss()
    }

    private func hideKeyboard() {
        focusedStep = nil
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}

private struct IngredientRow: View {
    let ingredient: RecipeIngredient
    let evaluation: IngredientEvaluation?

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: iconName)
                .foregroundStyle(iconColor)
                .frame(width: 20)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(ingredient.name.isEmpty ? ingredient.originalText : ingredient.name)
                    .foregroundStyle(.primary)
                Text(ingredient.amountDescription)
                    .font(.caption)
                    .foregroundStyle(ingredient.quantity == nil && !ingredient.isExcluded ? Color.orange : Color.secondary)
                if ingredient.isExcluded {
                    Text("Excluded from nutrition").font(.caption).foregroundStyle(.secondary)
                } else if ingredient.manualMacros != nil {
                    Text("Values entered manually").font(.caption).foregroundStyle(.secondary)
                } else if let food = ingredient.food {
                    Text("\(food.displayName) · \(food.state.label)").font(.caption).foregroundStyle(.secondary)
                } else {
                    Text("Choose a food or enter values").font(.caption).foregroundStyle(.red)
                }
                if let issue = evaluation?.issue, ingredient.food != nil {
                    Text(issue.message).font(.caption2).foregroundStyle(.red)
                }
            }
            Spacer()
            if let macros = evaluation?.macros {
                Text(Nutrient.energy.format(macros.energyKcal))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Edit ingredient")
    }

    private var iconName: String {
        guard let evaluation else { return "circle" }
        if ingredient.isExcluded { return "minus.circle" }
        return evaluation.status.systemImage
    }

    private var iconColor: Color {
        guard let evaluation else { return .secondary }
        if ingredient.isExcluded { return .secondary }
        return evaluation.status.color
    }
}

/// Shown before saving when the library has similar recipes. Never merges.
struct DuplicateWarningView: View {
    let candidates: [DuplicateCandidate]
    let isImport: Bool
    var onSaveAnyway: () -> Void
    var onCancel: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Label("Your library already has \(candidates.count == 1 ? "a similar recipe" : "\(candidates.count) similar recipes").", systemImage: "doc.on.doc")
                        .font(.headline)
                }
                Section("Similar recipes") {
                    ForEach(candidates) { candidate in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(candidate.title).font(.body.weight(.medium))
                            Text(candidate.reasons.map(\.label).joined(separator: " · "))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text("Similarity \(candidate.score.formatted(.percent.precision(.fractionLength(0))))")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                Section {
                    Button("Save Anyway") {
                        dismiss()
                        onSaveAnyway()
                    }
                    Button(isImport ? "Cancel Import" : "Keep Editing", role: isImport ? .destructive : .cancel) {
                        dismiss()
                        onCancel()
                    }
                } footer: {
                    Text("NutiFit never merges recipes automatically. Saving keeps both.")
                }
            }
            .navigationTitle("Possible Duplicate")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
        .interactiveDismissDisabled()
    }
}
