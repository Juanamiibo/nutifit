import SwiftUI
import UniformTypeIdentifiers

/// Entry point for every import. Each path ends in the review screen
/// (`RecipeEditorView` in `.review` mode); nothing is saved automatically.
struct ImportHubView: View {
    enum Mode: String, CaseIterable, Identifiable, CustomStringConvertible {
        case link, document, text
        var id: String { rawValue }
        var description: String { rawValue }
        var label: String {
            switch self {
            case .link: return "Link"
            case .document: return "Document"
            case .text: return "Text"
            }
        }
    }

    let profile: Profile
    var creatorName: String?
    @Environment(\.dismiss) private var dismiss
    @Environment(AppServices.self) private var services
    @Environment(ErrorCenter.self) private var errors
    @State private var mode: Mode
    @State private var linkText: String
    @State private var pastedText = ""
    @State private var pastedSourceLink = ""
    @State private var isWorking = false
    @State private var showingFileImporter = false
    @State private var restrictedResult: ImportResult?
    @State private var multipleResult: ImportResult?
    @State private var reviewDraft: RecipeDraft?
    @State private var didSave = false

    init(profile: Profile, initialMode: Mode = .link, initialLink: String = "", creatorName: String? = nil) {
        self.profile = profile
        self.creatorName = creatorName
        _mode = State(initialValue: initialMode)
        _linkText = State(initialValue: initialLink)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Import from", selection: $mode) {
                        ForEach(Mode.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }

                switch mode {
                case .link: linkSection
                case .document: documentSection
                case .text: textSection
                }

                if let restrictedResult {
                    restrictedSection(restrictedResult)
                }

                Section {
                    Button {
                        review(RecipeDraft(content: RecipeContent(source: RecipeSource(platform: .manual, author: creatorName))))
                    } label: {
                        Label("Enter Recipe Manually", systemImage: "square.and.pencil")
                    }
                } footer: {
                    Text("Every import opens a review screen first. Nothing is saved until you confirm.")
                }
            }
            .disabled(isWorking)
            .overlay {
                if isWorking {
                    ProgressView("Reading recipe…")
                        .padding()
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
                }
            }
            .navigationTitle("Import Recipe")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
            }
            .fileImporter(isPresented: $showingFileImporter, allowedContentTypes: RecipeImportService.supportedDocumentTypes) { result in
                switch result {
                case .success(let url): importDocument(url)
                case .failure(let error): errors.report(error, context: "File picker")
                }
            }
            .navigationDestination(isPresented: Binding(get: { multipleResult != nil }, set: { if !$0 { multipleResult = nil } })) {
                if let multipleResult {
                    DraftSelectionView(result: multipleResult) { draft in review(draft) }
                }
            }
            .sheet(item: $reviewDraft, onDismiss: { if didSave { dismiss() } }) { draft in
                RecipeEditorView(mode: .review(draft), profile: profile) { saved in
                    didSave = saved
                }
            }
            .errorAlert(errors)
        }
    }

    // MARK: Sections

    private var linkSection: some View {
        Section {
            TextField("https://…", text: $linkText, axis: .vertical)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            PasteButton(payloadType: String.self) { strings in
                if let first = strings.first { linkText = first }
            }
            Button {
                Task { await importLink() }
            } label: {
                Label("Import from Link", systemImage: "arrow.down.circle.fill")
            }
            .disabled(linkText.trimmingCharacters(in: .whitespaces).isEmpty || !services.connectivity.isOnline)
        } header: {
            Text("Paste a link")
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                if !services.connectivity.isOnline {
                    Text("You’re offline. Importing from a link needs a connection; you can still paste text or enter a recipe manually.")
                        .foregroundStyle(.orange)
                }
                Text("Recipe websites, food blogs and Cookidoo pages are read from their published recipe data. YouTube, TikTok and Instagram only share part of a post publicly; NutiFit uses what they make available and never signs in or bypasses restrictions.")
            }
        }
    }

    private var documentSection: some View {
        Section {
            Button {
                showingFileImporter = true
            } label: {
                Label("Choose File…", systemImage: "folder")
            }
        } header: {
            Text("From the Files app")
        } footer: {
            Text("TXT, PDF and DOCX documents, including recipes exported or printed from Cookidoo. If a document contains several recipes you can choose which one to import.")
        }
    }

    private var textSection: some View {
        Section {
            TextEditor(text: $pastedText)
                .frame(minHeight: 180)
                .overlay(alignment: .topLeading) {
                    if pastedText.isEmpty {
                        Text("Paste a caption, description or recipe text…")
                            .foregroundStyle(.tertiary)
                            .padding(.top, 8)
                            .padding(.leading, 4)
                            .allowsHitTesting(false)
                    }
                }
            TextField("Link to the original post (optional)", text: $pastedSourceLink)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button {
                let result = services.importer.importText(pastedText, sourceURL: pastedSourceLink.isEmpty ? nil : pastedSourceLink)
                handle(result)
            } label: {
                Label("Read Recipe", systemImage: "text.viewfinder")
            }
            .disabled(pastedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        } header: {
            Text("Paste text")
        } footer: {
            Text("Works for Instagram or TikTok captions you copy from the app, YouTube descriptions, messages or notes.")
        }
    }

    private func restrictedSection(_ result: ImportResult) -> some View {
        Section {
            ForEach(result.notices, id: \.self) { notice in
                Label(notice, systemImage: "lock.trianglebadge.exclamationmark").font(.subheadline)
            }
            Button("Paste the Text Instead") {
                pastedSourceLink = result.drafts.first?.content.source.url ?? linkText
                mode = .text
                restrictedResult = nil
            }
            Button("Continue and Complete Manually") {
                if let draft = result.drafts.first { review(draft) }
                restrictedResult = nil
            }
        } header: {
            Text("Couldn’t read this recipe")
        }
    }

    // MARK: Actions

    private func importLink() async {
        isWorking = true
        defer { isWorking = false }
        do {
            handle(try await services.importer.importLink(linkText))
        } catch {
            errors.report(error, context: "Import link")
        }
    }

    private func importDocument(_ url: URL) {
        isWorking = true
        defer { isWorking = false }
        do {
            handle(try services.importer.importDocument(at: url))
        } catch {
            errors.report(error, context: "Import document")
        }
    }

    private func handle(_ result: ImportResult) {
        var result = result
        if let creatorName {
            for index in result.drafts.indices where result.drafts[index].content.source.author == nil {
                result.drafts[index].content.source.author = creatorName
            }
        }
        if result.isRestricted {
            restrictedResult = result
        } else if result.drafts.count > 1 {
            multipleResult = result
        } else if let draft = result.drafts.first {
            review(draft)
        }
    }

    private func review(_ draft: RecipeDraft) {
        didSave = false
        reviewDraft = draft
    }
}

/// A document with several recipes: pick the one to review.
struct DraftSelectionView: View {
    let result: ImportResult
    var onSelect: (RecipeDraft) -> Void

    var body: some View {
        List {
            Section {
                ForEach(result.drafts) { draft in
                    Button {
                        onSelect(draft)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(draft.content.title.isEmpty ? "Untitled recipe" : draft.content.title)
                                .font(.headline)
                            Text(summary(draft))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                }
            } footer: {
                Text("You can import the others afterwards by choosing the document again.")
            }
        }
        .navigationTitle("\(result.drafts.count) Recipes Found")
    }

    private func summary(_ draft: RecipeDraft) -> String {
        var text = "\(draft.content.ingredients.count) ingredients · \(draft.content.steps.count) steps"
        if let servings = draft.content.servings { text += " · \(Formatting.quantity(servings)) servings" }
        return text
    }
}
