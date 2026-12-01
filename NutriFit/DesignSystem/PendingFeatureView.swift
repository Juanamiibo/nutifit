import SwiftUI

/// Honest placeholder for a tab whose feature has not been built yet.
/// Removed tab by tab as each development phase is completed.
struct PendingFeatureView: View {
    let title: String
    let systemImage: String
    let message: String

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: systemImage)
        } description: {
            Text(message)
        }
    }
}
