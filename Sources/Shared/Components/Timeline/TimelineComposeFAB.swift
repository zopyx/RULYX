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
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 56, height: 56)
                    .background(
                        Circle().fill(
                            LinearGradient(
                                colors: [Color.skyPrimary, Color.skyPrimary.opacity(0.82)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    )
                    .overlay(
                        Circle().stroke(Color.white.opacity(0.25), lineWidth: 1)
                    )
                    .shadow(color: Color.skyPrimary.opacity(0.42), radius: 14, y: 8)
            }
            .accessibilityLabel(loc("timeline.new_post"))
            .padding(.trailing, 16)
            .padding(.bottom, 16)
            .transition(.scale.combined(with: .opacity))
        }
    }
}

#Preview {
    VStack {
        Spacer()
        HStack {
            Spacer()
            TimelineComposeFAB(isVisible: true, action: {})
        }
    }
}
