import SwiftUI

struct RecipesView: View {
    var body: some View {
        NavigationStack {
            PendingFeatureView(
                title: "Recipe Library",
                systemImage: "book",
                message: "Creating, searching and filtering recipes is the next feature to be built."
            )
            .navigationTitle("Recipes")
        }
    }
}
