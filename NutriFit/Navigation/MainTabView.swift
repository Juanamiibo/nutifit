import SwiftUI
import NutriFitData

enum AppTab: Hashable {
    case home
    case recipes
    case plan
    case diary
    case profile
}

/// The five main tabs. Personal tabs receive the active profile explicitly.
struct MainTabView: View {
    let profile: Profile
    @Binding var selection: AppTab

    var body: some View {
        TabView(selection: $selection) {
            Tab("Home", systemImage: "heart.text.square", value: AppTab.home) {
                HomeView(profile: profile)
            }
            Tab("Recipes", systemImage: "book", value: AppTab.recipes) {
                RecipesView(profile: profile)
            }
            Tab("Plan", systemImage: "calendar", value: AppTab.plan) {
                PlanView(profile: profile)
            }
            Tab("Diary", systemImage: "list.bullet.rectangle", value: AppTab.diary) {
                DiaryView(profile: profile)
            }
            Tab("Profile", systemImage: "person.crop.circle", value: AppTab.profile) {
                ProfileView(activeProfile: profile)
            }
        }
    }
}
