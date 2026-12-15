import SwiftUI
import SwiftData
import NutriFitCore
import NutriFitData

/// Everything the week's plan needs, added up. Tap an item when it is bought.
struct ShoppingListView: View {
    let profileID: UUID
    let week: PlanWeek

    @Environment(\.modelContext) private var context
    @Query private var meals: [PlannedMeal]
    @Query private var recipes: [Recipe]
    @Query private var checks: [ShoppingCheck]
    @State private var error: NutriFitError?

    init(profileID: UUID, week: PlanWeek) {
        self.profileID = profileID
        self.week = week
        _meals = Query(filter: PlannedMeal.inWeek(week, of: profileID))
        let weekValue = week.start.rawValue
        _checks = Query(filter: #Predicate<ShoppingCheck> { $0.profileID == profileID && $0.weekValue == weekValue })
    }

    var body: some View {
        let shopping = meals.shoppingList(recipes: recipes)
        let toBuy = shopping.list.items.filter { !checks.covers($0) }
        let bought = shopping.list.items.filter { checks.covers($0) }
        List {
            if !shopping.notIncluded.isEmpty {
                Section {
                    Label(
                        "Not included (no ingredients, or no longer in the library): \(shopping.notIncluded.joined(separator: ", ")).",
                        systemImage: "exclamationmark.triangle"
                    )
                    .font(.subheadline)
                    .foregroundStyle(.orange)
                }
            }
            if !toBuy.isEmpty {
                Section("To Buy (\(toBuy.count))") {
                    ForEach(toBuy) { row($0, isBought: false) }
                }
            }
            if !bought.isEmpty {
                Section("Got It (\(bought.count))") {
                    ForEach(bought) { row($0, isBought: true) }
                }
            }
        }
        .overlay {
            if shopping.list.items.isEmpty && shopping.notIncluded.isEmpty {
                ContentUnavailableView(
                    "Nothing to Buy",
                    systemImage: "cart",
                    description: Text("Plan recipes for this week and their ingredients appear here.")
                )
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                ShareLink(item: ShoppingList.text(title: "Shopping List · \(week.displayText)", items: toBuy))
                    .disabled(toBuy.isEmpty)
                    .accessibilityIdentifier("shareShoppingList")
            }
        }
        .errorAlert($error)
    }

    private func row(_ item: ShoppingItem, isBought: Bool) -> some View {
        Button {
            setBought(item, !isBought)
        } label: {
            HStack(alignment: .firstTextBaseline) {
                Image(systemName: isBought ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isBought ? Color.green : Color.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name)
                        .strikethrough(isBought)
                        .foregroundStyle(isBought ? Color.secondary : Color.primary)
                    Text(item.recipes.joined(separator: ", "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Spacer()
                Text(item.amountText)
                    .monospacedDigit()
                    .multilineTextAlignment(.trailing)
                    .foregroundStyle(isBought ? Color.secondary : Color.primary)
            }
        }
        .accessibilityIdentifier("shopping-\(item.key)")
    }

    private func setBought(_ item: ShoppingItem, _ isBought: Bool) {
        do {
            try PlanStore(context: context, profileID: profileID).setChecked(item, isBought, in: week)
        } catch {
            self.error = NutriFitError(error, operation: "update the shopping list")
        }
    }
}
