import SwiftUI

// MARK: - SkeletonRow

/// A placeholder row matching the layout of `BlueskyActorRow` — circle + two text lines.
/// Used as a shimmer/skeleton loading state while data is being fetched.
///
/// Purely decorative: hidden from VoiceOver (the surrounding list/panel announces loading)
/// and scaled with Dynamic Type so the placeholder roughly matches the real row's height.
struct SkeletonRow: View {
    @ScaledMetric(relativeTo: .body) private var avatarSize: CGFloat = 40
    @ScaledMetric(relativeTo: .subheadline) private var titleBarHeight: CGFloat = 14
    @ScaledMetric(relativeTo: .caption) private var captionBarHeight: CGFloat = 10

    // MARK: - Body

    var body: some View {
        HStack(spacing: 12) {
            Circle()
                .fill(.quaternary)
                .frame(width: avatarSize, height: avatarSize)

            VStack(alignment: .leading, spacing: 6) {
                RoundedRectangle(cornerRadius: 4)
                    .fill(.quaternary)
                    .frame(height: titleBarHeight)
                    .frame(maxWidth: 160, alignment: .leading)

                RoundedRectangle(cornerRadius: 4)
                    .fill(.quaternary)
                    .frame(height: captionBarHeight)
                    .frame(maxWidth: 100, alignment: .leading)
            }

            Spacer()
        }
        .padding(.vertical, 8)
        .accessibilityHidden(true)
    }
}

// MARK: - SkeletonCard

/// A card-shaped skeleton placeholder with circle avatar and two text bars.
struct SkeletonCard: View {
    @ScaledMetric(relativeTo: .body) private var avatarSize: CGFloat = 36
    @ScaledMetric(relativeTo: .body) private var barHeight: CGFloat = 12

    // MARK: - Body

    var body: some View {
        HStack(spacing: 12) {
            Circle()
                .fill(.quaternary)
                .frame(width: avatarSize, height: avatarSize)

            VStack(alignment: .leading, spacing: 4) {
                RoundedRectangle(cornerRadius: 4)
                    .fill(.quaternary)
                    .frame(height: barHeight)

                RoundedRectangle(cornerRadius: 4)
                    .fill(.quaternary)
                    .frame(height: barHeight)
                    .frame(maxWidth: 80, alignment: .leading)
            }

            Spacer()
        }
        .padding(12)
        .background(Color(.systemGray6))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .accessibilityHidden(true)
    }
}

// MARK: - SkeletonGrid

/// A 2-column grid of `SkeletonCard` placeholders.
struct SkeletonGrid: View {
    // MARK: - Body

    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())]) {
            ForEach(0 ..< 4) { _ in
                SkeletonCard()
            }
        }
        .accessibilityHidden(true)
    }
}

#Preview {
    List {
        SkeletonRow()
        SkeletonRow()
        SkeletonRow()
    }
    .listStyle(.insetGrouped)
}
