import Foundation
import SwiftUI

/// Wraps an error message as an `Identifiable` value so SwiftUI alerts can be
/// driven from an optional.
struct IdentifiableError: Identifiable {
    let id = UUID()
    let message: String
}

// MARK: - View convenience modifier

extension View {
    /// Drop-in replacement for the iOS 15–25 `.alert(_:item:actions:message:)` overload,
    /// which was removed in iOS 26.
    ///
    /// Converts `Binding<IdentifiableError?>` to the `isPresented:presenting:` form that
    /// iOS 26 accepts, and automatically renders `Text(error.message)` in the message slot
    /// (the invariant shared by every call site that uses `IdentifiableError`).
    ///
    /// Usage is identical to the removed overload except for the `errorItem:` label
    /// (chosen to avoid ambiguity with the remaining `isPresented:` overload):
    /// ```swift
    /// .alertError("Couldn't Save", item: $saveError) { _ in
    ///     Button("OK", role: .cancel) { saveError = nil }
    /// }
    /// ```
    func alertError<A: View>(
        _ title: String,
        item: Binding<IdentifiableError?>,
        @ViewBuilder actions: @escaping (IdentifiableError) -> A
    ) -> some View {
        // `presenting:` receives the Optional directly; SwiftUI unwraps it before
        // passing the non-optional value to the `actions` and `message` closures,
        // so `error` below is `IdentifiableError`, not `IdentifiableError?`.
        alert(
            title,
            isPresented: Binding(
                get: { item.wrappedValue != nil },
                set: { if !$0 { item.wrappedValue = nil } }
            ),
            presenting: item.wrappedValue,
            actions: actions,
            message: { Text($0.message) }
        )
    }
}
