import SwiftUI

/// Shown when the local database cannot be opened. Nothing is deleted.
struct StartupErrorView: View {
    let details: String

    var body: some View {
        ContentUnavailableView {
            Label("NutriFit Can't Open Your Data", systemImage: "exclamationmark.triangle")
        } description: {
            VStack(spacing: 12) {
                Text("Your data has not been deleted. Close NutriFit completely and open it again.")
                Text(details)
                    .font(.footnote.monospaced())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        }
    }
}

#Preview {
    StartupErrorView(details: "Example error details")
}
