import SwiftUI
import NutriFitCore

/// First import mechanism: paste the text of a recipe (from a web page, an
/// Instagram or TikTok caption, a YouTube description, a message...). The
/// result opens in the recipe editor for review; nothing is saved until Save.
struct ImportRecipeView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var review: Review?

    /// One parsed text, shown in the editor.
    struct Review: Identifiable {
        let id = UUID()
        let imported: ImportedRecipe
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
                } header: {
                    Text("Recipe Text")
                } footer: {
                    Text("Copy the recipe from any app (a website, an Instagram or TikTok post, a YouTube description, Cookidoo…) and paste it here. Title first; headings such as “Ingredients” and “Preparation” help.")
                }
                Section {
                    Button("Review Recipe") {
                        review = Review(imported: RecipeTextImporter.parse(text))
                    }
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("reviewImportButton")
                } footer: {
                    Text("Links, files (TXT, PDF, DOCX) and saved creators will be added later, one at a time.")
                }
            }
            .navigationTitle("Import Recipe")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .sheet(item: $review, onDismiss: { dismiss() }) { review in
                RecipeEditorView(mode: .imported(review.imported))
            }
        }
    }
}

