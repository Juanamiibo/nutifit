import SwiftUI
import NutriFitData

struct DiaryView: View {
    let profile: Profile

    var body: some View {
        NavigationStack {
            PendingFeatureView(
                title: "Food Diary",
                systemImage: "list.bullet.rectangle",
                message: "Logging breakfast, lunch, snack and dinner will be available after the nutrition engine."
            )
            .navigationTitle("Diary")
        }
    }
}
