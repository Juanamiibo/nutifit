import SwiftUI
import SwiftData
import NutriFitCore
import NutriFitData

/// Sheet to add a profile or rename an existing one.
struct ProfileEditorView: View {
    enum Mode: Identifiable {
        case create
        case rename(Profile)

        var id: String {
            switch self {
            case .create: "create"
            case .rename(let profile): profile.id.uuidString
            }
        }
    }

    let mode: Mode

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var error: NutriFitError?
    @FocusState private var nameFocused: Bool

    init(mode: Mode) {
        self.mode = mode
        switch mode {
        case .create: _name = State(initialValue: "")
        case .rename(let profile): _name = State(initialValue: profile.name)
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name", text: $name)
                    .textContentType(.givenName)
                    .submitLabel(.done)
                    .focused($nameFocused)
                    .onSubmit(save)
                    .accessibilityIdentifier("profileEditorNameField")
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .errorAlert($error)
            .onAppear { nameFocused = true }
        }
        .presentationDetents([.medium])
    }

    private var title: String {
        switch mode {
        case .create: "New Profile"
        case .rename: "Rename Profile"
        }
    }

    private func save() {
        let store = ProfileStore(context: context)
        do {
            switch mode {
            case .create:
                try store.create(name: name)
            case .rename(let profile):
                try store.rename(profile, to: name)
            }
            dismiss()
        } catch {
            self.error = NutriFitError(error, operation: "save the profile")
        }
    }
}
