import SwiftUI
import SwiftData
import PhotosUI
import NutriFitCore
import NutriFitData

/// Create or edit a recipe. Checks for possible duplicates before saving.
struct RecipeEditorView: View {
    enum Mode {
        case create
        case edit(Recipe)
        /// A recipe read from text: shown for review; nothing is saved until Save.
        case imported(ImportedRecipe)
    }

    /// A save waiting for the user's decision about possible duplicates.
    struct DuplicateReview: Identifiable {
        let id = UUID()
        let draft: RecipeDraft
        let matches: [Recipe]
    }

    let mode: Mode

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var form: RecipeForm
    @State private var photoItem: PhotosPickerItem?
    @State private var review: DuplicateReview?
    /// Set when the user chose "Save Anyway"; saved once the review sheet is gone.
    @State private var approvedDraft: RecipeDraft?
    @State private var error: NutriFitError?

    init(mode: Mode) {
        self.mode = mode
        switch mode {
        case .create:
            _form = State(initialValue: RecipeForm())
        case .edit(let recipe):
            _form = State(initialValue: RecipeForm(draft: recipe.draft))
        case .imported(let imported):
            _form = State(initialValue: RecipeForm(draft: imported.draft))
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                if case .imported(let imported) = mode {
                    Section {
                        Label("Imported. Review every field before saving.", systemImage: "square.and.arrow.down")
                            .font(.subheadline.weight(.semibold))
                        if !imported.missing.isEmpty {
                            Text("To check or complete: \(imported.missing.joined(separator: ", ")).")
                                .font(.subheadline)
                                .foregroundStyle(.orange)
                                .accessibilityIdentifier("importMissing")
                        }
                    }
                }
                Section {
                    TextField("Title", text: $form.title)
                        .font(.headline)
                        .accessibilityIdentifier("recipeTitleField")
                    TextField("Description", text: $form.summary, axis: .vertical)
                        .lineLimit(2...5)
                }

                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Meals")
                        MealTagPicker(selection: $form.meals)
                    }
                    .padding(.vertical, 2)
                    Picker("Method", selection: $form.prepMethod) {
                        Text("None").tag(PrepMethod?.none)
                        ForEach(PrepMethod.allCases) { method in
                            Text(method.displayName).tag(PrepMethod?.some(method))
                        }
                    }
                    Stepper("Servings: \(form.servings)", value: $form.servings, in: RecipeDraft.servingsRange)
                    InputRow(title: "Preparation Time", unit: "min", text: $form.prepMinutes, keyboard: .numberPad)
                } header: {
                    Text("Details")
                } footer: {
                    Text("Choose every meal this recipe suits; it is used to search, filter and suggest.")
                }

                Section {
                    Picker("Values Are", selection: $form.nutritionBasis) {
                        ForEach(NutritionBasis.allCases) { basis in
                            Text(basis.displayName).tag(basis)
                        }
                    }
                    .pickerStyle(.segmented)
                    InputRow(title: "Calories", unit: "kcal", text: $form.energyKcal, identifier: "caloriesField")
                    InputRow(title: "Protein", unit: "g", text: $form.protein, identifier: "proteinField")
                    InputRow(title: "Carbohydrates", unit: "g", text: $form.carbohydrates, identifier: "carbohydratesField")
                    InputRow(title: "Fat", unit: "g", text: $form.fat, identifier: "fatField")
                } header: {
                    Text("Nutrition")
                } footer: {
                    Text(nutritionFooter)
                }

                Section {
                    TextEditor(text: $form.ingredients)
                        .frame(minHeight: 120)
                        .accessibilityIdentifier("ingredientsEditor")
                } header: {
                    Text("Ingredients")
                } footer: {
                    Text("One per line, for example “200 g chickpeas” or “2 eggs”.")
                }

                Section("Instructions") {
                    TextEditor(text: $form.instructions)
                        .frame(minHeight: 120)
                }

                Section("Photo") {
                    if let data = form.imageData, let image = UIImage(data: data) {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                            .frame(height: 160)
                            .clipped()
                            .listRowInsets(EdgeInsets())
                    }
                    // The label closure is @Sendable: compute its text outside.
                    let photoLabel = form.imageData == nil ? "Add Photo" : "Change Photo"
                    PhotosPicker(selection: $photoItem, matching: .images) {
                        Label(photoLabel, systemImage: "photo")
                    }
                    if form.imageData != nil {
                        Button("Remove Photo", role: .destructive) {
                            form.imageData = nil
                            photoItem = nil
                        }
                    }
                }

                Section("More") {
                    TextField("Source (link or name)", text: $form.source)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("Notes", text: $form.notes, axis: .vertical)
                        .lineLimit(2...6)
                    Toggle("Favorite", isOn: $form.isFavorite)
                }
            }
            .navigationTitle(isCreating ? "New Recipe" : "Edit Recipe")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled(form.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier("saveRecipeButton")
                }
            }
            .onChange(of: photoItem) { _, item in
                loadPhoto(item)
            }
            .sheet(item: $review, onDismiss: saveApprovedDraft) { review in
                DuplicateReviewView(
                    newRecipe: RecipeFacts(id: UUID(), draft: review.draft),
                    existing: review.matches.map(\.facts),
                    onSaveAnyway: {
                        approvedDraft = review.draft
                        self.review = nil
                    },
                    onCancel: { self.review = nil }
                )
            }
            .errorAlert($error)
        }
        .interactiveDismissDisabled()
    }

    private var isCreating: Bool {
        if case .edit = mode { return false }
        return true
    }

    private var nutritionFooter: String {
        guard let nutrition = try? form.nutrition() else {
            return "Enter all four values, or leave them empty if you don't know them."
        }
        let servings = form.servings
        switch nutrition.basis {
        case .perServing:
            return "Whole recipe (\(servings) servings): \(NutritionFormat.summary(nutrition.total(servings: servings)))"
        case .wholeRecipe:
            return "Per serving: \(NutritionFormat.summary(nutrition.perServing(servings: servings)))"
        }
    }

    private func save() {
        do {
            let draft = try form.makeDraft()
            let store = RecipeStore(context: context)
            var editedID: UUID?
            var titleChanged = true
            if case .edit(let recipe) = mode {
                editedID = recipe.id
                titleChanged = Validation.comparisonKey(recipe.title) != Validation.comparisonKey(draft.title)
            }
            if titleChanged {
                let matches = try store.possibleDuplicates(of: draft, excluding: editedID)
                if !matches.isEmpty {
                    review = DuplicateReview(draft: draft, matches: matches)
                    return
                }
            }
            commit(draft)
        } catch {
            self.error = NutriFitError(error, operation: "save the recipe")
        }
    }

    private func saveApprovedDraft() {
        guard let draft = approvedDraft else { return }
        approvedDraft = nil
        commit(draft)
    }

    private func commit(_ draft: RecipeDraft) {
        let store = RecipeStore(context: context)
        do {
            switch mode {
            case .create, .imported:
                try store.create(draft)
            case .edit(let recipe):
                try store.update(recipe, with: draft)
            }
            dismiss()
        } catch {
            self.error = NutriFitError(error, operation: "save the recipe")
        }
    }

    private func loadPhoto(_ item: PhotosPickerItem?) {
        guard let item else { return }
        Task {
            do {
                guard let data = try await item.loadTransferable(type: Data.self),
                      let jpeg = ImageProcessing.downscaledJPEG(from: data) else {
                    error = .invalidInput(field: "Photo", reason: "This image could not be read.")
                    return
                }
                form.imageData = jpeg
            } catch {
                self.error = .invalidInput(field: "Photo", reason: "This image could not be loaded.")
            }
        }
    }
}
