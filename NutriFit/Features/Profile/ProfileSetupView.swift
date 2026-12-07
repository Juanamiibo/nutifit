import SwiftUI
import SwiftData
import NutriFitCore
import NutriFitData

/// First launch: create the first profile.
struct ProfileSetupView: View {
    @Environment(\.modelContext) private var context
    @Environment(ProfileSession.self) private var session
    @State private var name = ""
    @State private var error: NutriFitError?
    @FocusState private var nameFocused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Your name", text: $name)
                        .textContentType(.givenName)
                        .submitLabel(.done)
                        .focused($nameFocused)
                        .onSubmit(create)
                        .accessibilityIdentifier("profileNameField")
                } header: {
                    Text("Create Your Profile")
                } footer: {
                    Text("NutriFit is for one person per iPhone. Your diary, goals and water records stay private on this iPhone; the recipe library is shared.")
                }

                Section {
                    Button("Continue", action: create)
                        .frame(maxWidth: .infinity)
                        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier("createProfileButton")
                }
            }
            .navigationTitle("Welcome to NutriFit")
            .errorAlert($error)
            .onAppear { nameFocused = true }
        }
    }

    private func create() {
        do {
            let profile = try ProfileStore(context: context).create(name: name)
            session.activate(profile.id)
        } catch {
            self.error = NutriFitError(error, operation: "create the profile")
        }
    }
}
