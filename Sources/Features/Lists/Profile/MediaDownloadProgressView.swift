import SwiftUI

/// Compact bulk-download status panel. It observes only download state so
/// segment-level updates do not force the media grid to redraw.
struct MediaDownloadProgressView: View {
    @ObservedObject var state: MediaDownloadProgressState
    let onCancel: () -> Void

    var body: some View {
        HStack(spacing: RulyxSpacing.sm + 2) {
            Image(systemName: "arrow.down.circle.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.skyPrimary)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(loc: "profile.media.download_selected")
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    Text(state.fractionCompleted, format: .percent.precision(.fractionLength(0)))
                        .font(.caption.monospacedDigit().weight(.semibold))
                        .foregroundStyle(.secondary)
                }

                ProgressView(value: state.fractionCompleted, total: 1)
                    .tint(Color.skyPrimary)

                HStack(spacing: RulyxSpacing.sm) {
                    Text(progressDescription)
                    if let detail = state.detail, !detail.isEmpty {
                        Text(detail)
                            .lineLimit(1)
                    }
                }
                .font(.caption2)
                .monospacedDigit()
                .foregroundStyle(.secondary)
            }

            Button(action: onCancel) {
                Image(systemName: "xmark")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(Color.rulyxInset))
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(loc("actions.cancel"))
        }
        .padding(.horizontal, RulyxSpacing.md)
        .padding(.vertical, RulyxSpacing.sm)
        .background(Color.rulyxCard)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.rulyxSeparator).frame(height: 1)
        }
        .accessibilityElement(children: .contain)
    }

    private var progressDescription: String {
        loc("common.progress.hint")
            .replacingOccurrences(of: "{title}", with: loc("profile.media.download_files"))
            .replacingOccurrences(of: "{completedCount}", with: "\(state.completedItems)")
            .replacingOccurrences(of: "{totalCount}", with: "\(state.totalItems)")
    }
}
