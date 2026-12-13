import SwiftUI
import SwiftData
import NutriFitCore
import NutriFitData

/// The recipes of a Recipe Builder folder, for review: nothing is imported until
/// the user taps Import. New recipes start selected; possible duplicates do not;
/// recipes already in the library and unreadable files cannot be selected.
struct RecipeFolderImportView: View {
    let items: [RecipeFolderItem]
    /// Called after importing, before this screen closes.
    let onFinished: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @State private var rows: [Row] = []
    @State private var summary: String?
    @State private var error: NutriFitError?

    struct Row: Identifiable {
        let item: RecipeFolderItem
        let status: Status
        var isSelected: Bool
        var id: String { item.id }
    }

    enum Status: Equatable {
        case new
        case possibleDuplicate(of: [String])
        case alreadyInLibrary
        case sameAsAnotherFile
        case unreadable(String)

        var canImport: Bool {
            switch self {
            case .new, .possibleDuplicate: true
            case .alreadyInLibrary, .sameAsAnotherFile, .unreadable: false
            }
        }
    }

    private var selectedCount: Int { rows.filter(\.isSelected).count }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach($rows) { $row in
                        Toggle(isOn: $row.isSelected) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(title(of: row))
                                Text(detail(of: row))
                                    .font(.caption)
                                    .foregroundStyle(row.status.canImport ? Color.secondary : Color.orange)
                            }
                        }
                        .disabled(!row.status.canImport)
                        .accessibilityIdentifier("recipeFileRow")
                    }
                } header: {
                    Text(header)
                } footer: {
                    Text("Recipes that look like one already in your library are not selected: select them only if they are different recipes. Import on one iPhone only; the shared folder brings the recipes to the other one.")
                }
            }
            .navigationTitle("Review Recipes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Import (\(selectedCount))") { importSelected() }
                        .disabled(selectedCount == 0)
                        .accessibilityIdentifier("importSelectedRecipesButton")
                }
            }
            .onAppear(perform: loadRows)
            .alert("Import Finished", isPresented: Binding(get: { summary != nil }, set: { if !$0 { summary = nil } })) {
                Button("OK") {
                    onFinished()
                    dismiss()
                }
            } message: {
                Text(summary ?? "")
            }
            .errorAlert($error)
        }
    }

    private var header: String {
        let new = rows.filter { $0.status == .new }.count
        return "\(rows.count) files · \(new) new"
    }

    private func title(of row: Row) -> String {
        guard let recipe = row.item.recipe else { return row.item.fileName }
        if let number = recipe.number {
            let digits = String(number)
            return String(repeating: "0", count: max(0, 4 - digits.count)) + digits + " · " + recipe.draft.title
        }
        return recipe.draft.title
    }

    private func detail(of row: Row) -> String {
        var notes: [String] = []
        switch row.status {
        case .unreadable(let problem): return "Can't be imported: \(problem)"
        case .alreadyInLibrary: return "Already in your library"
        case .sameAsAnotherFile: return "Same recipe as another file in the folder"
        case .possibleDuplicate(let titles):
            notes.append("Possibly the same as “\(titles.joined(separator: "”, “"))”")
        case .new:
            break
        }
        let missing = (row.item.recipe?.missing ?? []) + (row.item.imageNotFound ? ["Image not found"] : [])
        if !missing.isEmpty {
            notes.append("To complete: \(missing.joined(separator: ", "))")
        }
        return notes.isEmpty ? "Ready to import" : notes.joined(separator: " · ")
    }

    private func loadRows() {
        guard rows.isEmpty else { return }
        let store = RecipeStore(context: context)
        var seen = Set<UUID>()
        do {
            rows = try items.map { item in
                guard let recipe = item.recipe else {
                    return Row(item: item, status: .unreadable(item.problem ?? "Unknown problem."), isSelected: false)
                }
                guard seen.insert(recipe.id).inserted else {
                    return Row(item: item, status: .sameAsAnotherFile, isSelected: false)
                }
                let status: Status
                switch try store.status(of: recipe) {
                case .new: status = .new
                case .alreadyInLibrary: status = .alreadyInLibrary
                case .possibleDuplicate(let titles): status = .possibleDuplicate(of: titles)
                }
                return Row(item: item, status: status, isSelected: status == .new)
            }
        } catch {
            self.error = NutriFitError(error, operation: "check the recipes")
        }
    }

    private func importSelected() {
        let store = RecipeStore(context: context)
        var imported = 0
        var failures: [String] = []
        for row in rows where row.isSelected {
            guard let recipe = row.item.recipe else { continue }
            // Pictures are stored like the editor stores them: JPEG, at most 1600 px.
            let image = row.item.imageData.flatMap { ImageProcessing.downscaledJPEG(from: $0) }
            do {
                try store.importFile(recipe, imageData: image)
                imported += 1
            } catch {
                failures.append("\(recipe.draft.title): \(NutriFitError(error, operation: "import it").localizedDescription)")
            }
        }
        var text = imported == 1 ? "1 recipe imported." : "\(imported) recipes imported."
        if !failures.isEmpty {
            text += "\n\nNot imported:\n" + failures.joined(separator: "\n")
        }
        summary = text
    }
}
