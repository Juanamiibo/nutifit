import SwiftUI
import UniformTypeIdentifiers
import NutriFitCore
import NutriFitData

/// Ways to import recipes. Nothing is saved before the user reviews it:
/// - pasted text, or a .txt file: read into one recipe, opened in the recipe editor;
/// - a folder made by the NutriFit Recipe Builder on the computer
///   (tools/recipe-builder): every recipe file in it, listed for review.
struct ImportRecipeView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var review: Review?
    @State private var isPicking = false
    /// Kept after the picker closes, so the result knows what was chosen.
    @State private var pickerKind = PickerKind.folder
    @State private var folderReview: FolderReview?
    @State private var didImportFolder = false
    @State private var isReadingFolder = false
    @State private var error: NutriFitError?

    /// One parsed text, shown in the editor.
    struct Review: Identifiable {
        let id = UUID()
        let imported: ImportedRecipe
    }

    /// The files of one chosen folder, shown for review.
    struct FolderReview: Identifiable {
        let id = UUID()
        let items: [RecipeFolderItem]
    }

    /// What the file picker is choosing. One picker for both: two `.fileImporter`
    /// modifiers on the same view do not work reliably.
    enum PickerKind {
        case textFile, folder

        var types: [UTType] {
            switch self {
            case .textFile: [.plainText, .text]
            case .folder: [.folder]
            }
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextEditor(text: $text)
                        .frame(minHeight: 220)
                        .accessibilityIdentifier("importTextEditor")
                    if UIPasteboard.general.hasStrings {
                        Button("Paste from Clipboard", systemImage: "doc.on.clipboard") {
                            text = UIPasteboard.general.string ?? text
                        }
                    }
                    Button("Open Text File (.txt)", systemImage: "doc.text") {
                        pickerKind = .textFile
                        isPicking = true
                    }
                    .accessibilityIdentifier("openTextFileButton")
                } header: {
                    Text("Recipe Text")
                } footer: {
                    Text("Copy the recipe from any app (a website, an Instagram or TikTok post, a YouTube description, Cookidoo…) and paste it here, or open a .txt file with it. Title first; headings such as “Ingredients” and “Preparation” help.")
                }
                Section {
                    Button("Review Recipe") {
                        review = Review(imported: RecipeTextImporter.parse(text))
                    }
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("reviewImportButton")
                }
                Section {
                    Button {
                        pickerKind = .folder
                        isPicking = true
                    } label: {
                        if isReadingFolder {
                            HStack {
                                ProgressView()
                                Text("Reading the recipes…")
                            }
                        } else {
                            Label("Choose Recipe Builder Folder", systemImage: "folder")
                        }
                    }
                    .disabled(isReadingFolder)
                    .accessibilityIdentifier("chooseRecipeFolderButton")
                } header: {
                    Text("Recipe Files")
                } footer: {
                    Text("Recipes prepared on the computer with the NutriFit Recipe Builder. Copy its “NutriFit Recipes” folder to iCloud Drive and choose it here. You review the list before anything is imported.")
                }
            }
            .navigationTitle("Import Recipes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .fileImporter(isPresented: $isPicking, allowedContentTypes: pickerKind.types) { result in
                guard case .success(let url) = result else { return }
                switch pickerKind {
                case .textFile: readTextFile(url)
                case .folder: readFolder(url)
                }
            }
            .sheet(item: $review, onDismiss: { dismiss() }) { review in
                RecipeEditorView(mode: .imported(review.imported))
            }
            .sheet(item: $folderReview, onDismiss: { if didImportFolder { dismiss() } }) { review in
                RecipeFolderImportView(items: review.items) {
                    didImportFolder = true
                }
            }
            .errorAlert($error)
        }
    }

    /// Puts the file's text in the editor box, so the user sees exactly what is
    /// read, and opens the review.
    private func readTextFile(_ url: URL) {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            guard let content = RecipeTextImporter.decodeText(data),
                  !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                error = .invalidInput(field: "Text file", reason: "The file is empty or is not text.")
                return
            }
            text = content
            var imported = RecipeTextImporter.parse(content)
            if imported.draft.source == "Imported text" {
                imported.draft.source = url.lastPathComponent
            }
            review = Review(imported: imported)
        } catch {
            self.error = NutriFitError(error, operation: "read the file")
        }
    }

    /// Reads the folder in the background: files iCloud Drive has not downloaded
    /// yet are downloaded while reading, which can take a moment.
    private func readFolder(_ url: URL) {
        isReadingFolder = true
        Task {
            let accessing = url.startAccessingSecurityScopedResource()
            defer {
                if accessing { url.stopAccessingSecurityScopedResource() }
                isReadingFolder = false
            }
            do {
                let items = try await Task.detached { try RecipeFolderReader.read(folder: url) }.value
                showFolder(items)
            } catch {
                self.error = NutriFitError(error, operation: "read the folder")
            }
        }
    }

    private func showFolder(_ items: [RecipeFolderItem]) {
        guard !items.isEmpty else {
            error = .invalidInput(
                field: "Folder",
                reason: "No recipe files found. Choose the “NutriFit Recipes” folder made by the Recipe Builder."
            )
            return
        }
        folderReview = FolderReview(items: items)
    }
}
