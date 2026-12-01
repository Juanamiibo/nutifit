import SwiftUI
import NutriFitCore

extension View {
    /// Shows `error` in a standard alert while it is non-nil; dismissing clears it.
    func errorAlert(_ error: Binding<NutriFitError?>) -> some View {
        modifier(ErrorAlertModifier(error: error))
    }
}

private struct ErrorAlertModifier: ViewModifier {
    @Binding var error: NutriFitError?

    func body(content: Content) -> some View {
        content.alert(isPresented: isPresented, error: error) { _ in
            Button("OK", role: .cancel) {}
        } message: { error in
            if let suggestion = error.recoverySuggestion {
                Text(suggestion)
            }
        }
    }

    private var isPresented: Binding<Bool> {
        Binding(
            get: { error != nil },
            set: { if !$0 { error = nil } }
        )
    }
}
