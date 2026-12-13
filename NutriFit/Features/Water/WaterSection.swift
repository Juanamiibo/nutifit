import SwiftUI
import SwiftData
import NutriFitCore
import NutriFitData

/// Water of one day: total against the goal, quick add buttons and the records
/// of the day, each removable (to correct a mistake). Never mixed with calories.
struct WaterSection: View {
    let profileID: UUID
    let day: DayKey
    let goalMl: Double

    @Environment(\.modelContext) private var context
    @Query private var entries: [WaterEntry]
    @State private var error: NutriFitError?

    init(profileID: UUID, day: DayKey, goalMl: Double) {
        self.profileID = profileID
        self.day = day
        self.goalMl = goalMl
        let owner = profileID
        let value = day.rawValue
        _entries = Query(filter: #Predicate<WaterEntry> { $0.profileID == owner && $0.dayValue == value }, sort: \WaterEntry.loggedAt)
    }

    private var total: Double { entries.reduce(0) { $0 + $1.milliliters } }

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text("\(Int(total).formatted()) ml")
                        .font(.title2.weight(.bold))
                        .monospacedDigit()
                        .accessibilityIdentifier("waterTotal")
                    Text("of \(Int(goalMl).formatted()) ml")
                        .foregroundStyle(.secondary)
                }
                ProgressView(value: min(total / goalMl, 1))
                    .tint(.cyan)
                HStack {
                    ForEach([250, 330, 500], id: \.self) { amount in
                        Button("+\(amount) ml") { add(Double(amount)) }
                            .buttonStyle(.bordered)
                            .accessibilityIdentifier("water-\(amount)")
                    }
                }
            }
            .padding(.vertical, 4)
            stepRow(100)
            stepRow(50)
            if !entries.isEmpty {
                DisclosureGroup("Records (\(entries.count))") {
                    ForEach(entries) { entry in
                        HStack {
                            Text("\(Int(entry.milliliters)) ml")
                            Text(entry.loggedAt.formatted(date: .omitted, time: .shortened))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button {
                                remove(entry)
                            } label: {
                                Image(systemName: "minus.circle.fill")
                                    .foregroundStyle(.red)
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Remove \(Int(entry.milliliters)) ml")
                            .accessibilityIdentifier("removeWater")
                        }
                    }
                }
                .accessibilityIdentifier("waterRecords")
            }
        } header: {
            Text("Water")
        } footer: {
            Text("Logged too much? Use − to take it off. Water does not count towards calories.")
        }
        .errorAlert($error)
    }

    /// "100 ml   −  +": adds or takes off that amount each tap.
    private func stepRow(_ amount: Int) -> some View {
        HStack {
            Text("\(amount) ml")
            Spacer()
            Button {
                takeOff(Double(amount))
            } label: {
                Image(systemName: "minus.circle")
                    .font(.title2)
            }
            .buttonStyle(.borderless)
            .disabled(total <= 0)
            .accessibilityLabel("Remove \(amount) ml")
            .accessibilityIdentifier("water-minus-\(amount)")
            Button {
                add(Double(amount))
            } label: {
                Image(systemName: "plus.circle.fill")
                    .font(.title2)
            }
            .buttonStyle(.borderless)
            .padding(.leading, 12)
            .accessibilityLabel("Add \(amount) ml")
            .accessibilityIdentifier("water-plus-\(amount)")
        }
    }

    private func add(_ milliliters: Double) {
        do {
            try WaterStore(context: context, profileID: profileID).add(milliliters: milliliters, on: day)
        } catch {
            self.error = NutriFitError(error, operation: "save the water")
        }
    }

    private func takeOff(_ milliliters: Double) {
        do {
            try WaterStore(context: context, profileID: profileID).remove(milliliters: milliliters, on: day)
        } catch {
            self.error = NutriFitError(error, operation: "remove the water")
        }
    }

    private func remove(_ entry: WaterEntry) {
        do {
            try WaterStore(context: context, profileID: profileID).delete(entry)
        } catch {
            self.error = NutriFitError(error, operation: "remove the water record")
        }
    }
}
