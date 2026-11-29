import SwiftUI
import SwiftData

/// Creators the user follows manually. NutiFit does not monitor their accounts
/// and never sends notifications about new posts.
struct CreatorsView: View {
    let profile: Profile
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(ErrorCenter.self) private var errors
    @Query private var creators: [CreatorProfile]
    @State private var showingAdd = false
    @State private var pendingDeletion: CreatorProfile?

    init(profile: Profile) {
        self.profile = profile
        let profileID = profile.id
        _creators = Query(filter: #Predicate<CreatorProfile> { $0.profileID == profileID }, sort: \CreatorProfile.name)
    }

    var body: some View {
        NavigationStack {
            List {
                if creators.isEmpty {
                    ContentUnavailableView {
                        Label("No Creators", systemImage: "person.2")
                    } description: {
                        Text("Save the profiles of creators whose recipes you like, then import recipes from specific posts.")
                    } actions: {
                        Button("Add Creator") { showingAdd = true }.buttonStyle(.borderedProminent)
                    }
                    .listRowBackground(Color.clear)
                } else {
                    Section {
                        ForEach(creators) { creator in
                            NavigationLink {
                                CreatorDetailView(creator: creator, profile: profile)
                            } label: {
                                CreatorRow(creator: creator)
                            }
                            .swipeActions {
                                Button(role: .destructive) { pendingDeletion = creator } label: { Label("Delete", systemImage: "trash") }
                            }
                        }
                    } footer: {
                        Text("Following is manual: NutiFit doesn’t check these accounts or notify you about new posts.")
                    }
                }
            }
            .navigationTitle("Creators")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button { showingAdd = true } label: { Image(systemName: "plus") }.accessibilityLabel("Add creator")
                }
            }
            .sheet(isPresented: $showingAdd) { CreatorEditor(profile: profile) }
            .confirmationDialog("Remove “\(pendingDeletion?.name ?? "")”?", isPresented: Binding(get: { pendingDeletion != nil }, set: { if !$0 { pendingDeletion = nil } }), titleVisibility: .visible) {
                Button("Remove Creator", role: .destructive) {
                    if let creator = pendingDeletion {
                        errors.attempt("Delete creator") {
                            context.delete(creator)
                            try context.save()
                        }
                    }
                    pendingDeletion = nil
                }
            } message: {
                Text("Recipes you imported from this creator are kept.")
            }
            .errorAlert(errors)
        }
    }
}

private struct CreatorRow: View {
    let creator: CreatorProfile

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: Self.icon(for: creator.platform))
                .font(.title3)
                .frame(width: 32, height: 32)
                .background(Color(.tertiarySystemFill), in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading) {
                Text(creator.name).font(.headline)
                Text("\(creator.platform.label)\(creator.handle.isEmpty ? "" : " · @\(creator.handle)")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    static func icon(for platform: SourcePlatform) -> String {
        switch platform {
        case .youtube: return "play.rectangle.fill"
        case .instagram: return "camera"
        case .tiktok: return "music.note"
        case .cookidoo: return RecipeCategory.thermomix.systemImage
        default: return "globe"
        }
    }
}

struct CreatorDetailView: View {
    let creator: CreatorProfile
    let profile: Profile
    @Environment(\.openURL) private var openURL
    @Query(sort: \Recipe.title) private var recipes: [Recipe]
    @State private var postLink = ""
    @State private var showingImport = false

    private var importedRecipes: [Recipe] {
        recipes.filter { $0.content.source.author == creator.name }
    }

    var body: some View {
        List {
            Section {
                CreatorRow(creator: creator)
                if let url = creator.url {
                    Button { openURL(url) } label: { Label("Open Profile", systemImage: "arrow.up.right.square") }
                }
                if !creator.notes.isEmpty { Text(creator.notes).foregroundStyle(.secondary) }
            }
            Section {
                TextField("Link to a post", text: $postLink)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                PasteButton(payloadType: String.self) { strings in
                    if let first = strings.first { postLink = first }
                }
                Button {
                    showingImport = true
                } label: {
                    Label("Import Recipe from Post", systemImage: "square.and.arrow.down")
                }
                .disabled(postLink.trimmingCharacters(in: .whitespaces).isEmpty)
            } header: {
                Text("Import a post")
            } footer: {
                Text("Open the profile, copy the link of the post you want, and paste it here.")
            }
            if !importedRecipes.isEmpty {
                Section("Imported recipes") {
                    ForEach(importedRecipes) { recipe in
                        NavigationLink(recipe.title) {
                            RecipeDetailView(recipeID: recipe.id, profile: profile)
                        }
                    }
                }
            }
        }
        .navigationTitle(creator.name)
        .sheet(isPresented: $showingImport) {
            ImportHubView(profile: profile, initialMode: .link, initialLink: postLink, creatorName: creator.name)
        }
    }
}

private struct CreatorEditor: View {
    let profile: Profile
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(ErrorCenter.self) private var errors
    @State private var name = ""
    @State private var platform: SourcePlatform = .instagram
    @State private var handle = ""
    @State private var link = ""
    @State private var notes = ""

    private let platforms: [SourcePlatform] = [.instagram, .tiktok, .youtube, .website, .cookidoo]

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name", text: $name)
                Picker("Platform", selection: $platform) {
                    ForEach(platforms, id: \.self) { Text($0.label).tag($0) }
                }
                TextField("Username (optional)", text: $handle)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("Profile link", text: $link)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("Notes", text: $notes, axis: .vertical)
            }
            .navigationTitle("Add Creator")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .errorAlert(errors)
        }
    }

    private func save() {
        let trimmedLink = link.trimmingCharacters(in: .whitespaces)
        if !trimmedLink.isEmpty && SourceLinkClassifier.url(from: trimmedLink) == nil {
            errors.report(AppError.validation("The profile link isn’t a valid web address."))
            return
        }
        let cleanedHandle = handle.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "@"))
        let creator = CreatorProfile(profileID: profile.id, name: name.trimmingCharacters(in: .whitespaces), platform: platform,
                                     handle: cleanedHandle, urlString: trimmedLink, notes: notes)
        let saved = errors.attempt("Save creator") {
            context.insert(creator)
            try context.save()
        }
        if saved { dismiss() }
    }
}
