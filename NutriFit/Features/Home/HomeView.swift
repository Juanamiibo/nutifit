import SwiftUI
import NutriFitData

struct HomeView: View {
    let profile: Profile

    var body: some View {
        NavigationStack {
            PendingFeatureView(
                title: "Today",
                systemImage: "heart.text.square",
                message: "Your daily calories, macronutrients and water will appear here once the diary is available."
            )
            .navigationTitle("Hi, \(profile.name)")
        }
    }
}
