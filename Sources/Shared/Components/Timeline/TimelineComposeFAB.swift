import SwiftUI

/// Shared floating action button for composing new posts on timelines.
///
/// Renders a `square.and.pencil` icon in a filled sky-blue circle.
/// Supports animated appear/disappear via `isVisible` and standard
/// bottom-trailing overlay positioning.
struct TimelineComposeFAB: View {
    let isVisible: Bool
    let action: () -> Void

    var body: some View {
        if isVisible {
            Button(action: action) {
                Image(systemName: "square.and.pencil")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Color.skyPrimary)
                    .frame(width: 52, height: 52)
                    .background(
                        Circle().fill(.ultraThinMaterial)
                    )
                    .overlay(
                        Circle().stroke(Color.skyPrimary.opacity(0.28), lineWidth: 0.75)
                    )
                    .shadow(color: .black.opacity(0.14), radius: 10, y: 4)
            }
            .accessibilityLabel(loc("timeline.new_post"))
            .padding(.trailing, 16)
            .padding(.bottom, 16)
            .transition(.scale.combined(with: .opacity))
        }
    }
}
