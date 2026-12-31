import SwiftUI

struct ScreenableActor: Identifiable {
    let id: String
    let displayName: String
    let handle: String
    let description: String?
}

struct ActorScreenResult: Identifiable {
    let id: String
    let displayName: String
    let handle: String
    let scores: [String: Double]

    var topLabel: String {
        let sorted = scores.filter { $0.key != "safe" }.sorted { $0.value > $1.value }
        if let top = sorted.first, top.value > 0.3 {
            return "\(top.key) \(Int(top.value * 100))%"
        }
        return ""
    }

    var isRisky: Bool {
        scores["toxic"] ?? 0 > 0.3 || scores["harassment"] ?? 0 > 0.3 || scores["spam"] ?? 0 > 0.3
    }

    var isSpam: Bool {
        (scores["spam"] ?? 0) > 0.5
    }

    var isToxic: Bool {
        (scores["toxic"] ?? 0) > 0.5 || (scores["harassment"] ?? 0) > 0.5
    }

    var badgeColor: Color {
        if isToxic {
            .errorRed
        } else if isSpam {
            .warningOrange
        } else {
            .successGreen
        }
    }

    var badgeIcon: String {
        if isToxic {
            "exclamationmark.triangle.fill"
        } else if isSpam {
            "ladybug.fill"
        } else {
            "checkmark.circle.fill"
        }
    }
}

struct AIBatchScreenView: View {
    let actors: [ScreenableActor]
    @EnvironmentObject private var localizationManager: LocalizationManager
    @Environment(\.dismiss) private var dismiss

    @State private var results: [ActorScreenResult] = []
    @State private var isRunning = true

    var body: some View {
        NavigationStack {
            ZStack {
                Color.rulyxCanvas
                    .ignoresSafeArea()

                if isRunning {
                    VStack(spacing: RulyxSpacing.sm) {
                        ProgressView()
                            .controlSize(.small)
                            .tint(.skyPrimary)
                        Text(loc("ai.screen.running"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, RulyxSpacing.xl)
                    .padding(.vertical, 20)
                    .rulyxCard(cornerRadius: RulyxRadius.card, hasShadow: false)
                    .accessibilityElement(children: .combine)
                } else {
                    ScrollView {
                        LazyVStack(spacing: RulyxSpacing.sm) {
                            summaryCard

                            VStack(spacing: 0) {
                                ForEach(Array(results.enumerated()), id: \.element.id) { index, result in
                                    actorResultRow(result)
                                    if index < results.count - 1 {
                                        Rectangle()
                                            .fill(Color.rulyxSeparator)
                                            .frame(height: 1)
                                            .padding(.leading, 50)
                                    }
                                }
                            }
                            .rulyxCard(cornerRadius: RulyxRadius.card, hasShadow: false)
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 8)
                        .padding(.bottom, RulyxSpacing.xl)
                    }
                }
            }
            .pageTitle(loc("ai.screen.title"))
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(loc("actions.close")) { dismiss() }
                }
            }
            .task {
                await run()
            }
        }
    }

    private var summaryCard: some View {
        let total = results.count
        let toxic = results.filter(\.isToxic).count
        let spam = results.filter(\.isSpam).count
        let safe = total - toxic - spam
        return VStack(alignment: .leading, spacing: RulyxSpacing.xs) {
            Text(loc("ai.screen.summary").replacingOccurrences(of: "{total}", with: "\(total)"))
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)

            HStack(spacing: 0) {
                summaryBadge(color: .errorRed, icon: "exclamationmark.triangle.fill", count: toxic, label: loc("ai.screen.toxic"))
                Spacer(minLength: 0)
                summaryBadge(color: .warningOrange, icon: "ladybug.fill", count: spam, label: loc("ai.screen.spam"))
                Spacer(minLength: 0)
                summaryBadge(color: .successGreen, icon: "checkmark.circle.fill", count: safe, label: loc("ai.screen.safe"))
            }
            .padding(.horizontal, RulyxSpacing.md)
            .padding(.vertical, 10)
            .rulyxCard(cornerRadius: RulyxRadius.card, hasShadow: false)
        }
    }

    private func summaryBadge(color: Color, icon: String, count: Int, label: String) -> some View {
        VStack(spacing: 2) {
            Image(systemName: icon)
                .font(.caption.weight(.semibold))
                .foregroundStyle(color)
                .accessibilityHidden(true)
            Text("\(count)")
                .font(.title3.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(.primary)
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(minWidth: 70)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label): \(count)")
    }

    private func tone(for result: ActorScreenResult) -> RulyxPill.Tone {
        if result.isToxic {
            .red
        } else if result.isSpam {
            .orange
        } else {
            .green
        }
    }

    private func actorResultRow(_ result: ActorScreenResult) -> some View {
        let label = if result.isToxic {
            loc("ai.screen.toxic")
        } else if result.isSpam {
            loc("ai.screen.spam")
        } else {
            loc("ai.screen.safe")
        }
        return HStack(spacing: RulyxSpacing.sm) {
            RulyxIconTile(systemImage: result.badgeIcon, tint: result.badgeColor, size: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(result.displayName)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text("@\(result.handle)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: RulyxSpacing.xxs)
            RulyxPill(text: label, tone: tone(for: result))
        }
        .padding(.horizontal, RulyxSpacing.md)
        .padding(.vertical, 10)
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }

    private func run() async {
        let engine = InferenceEngine()
        var output: [ActorScreenResult] = []
        for actor in actors {
            let profileText = [actor.displayName, actor.handle, actor.description].compactMap(\.self).joined(separator: " ")
            let scores = engine.classify(text: profileText)
            output.append(ActorScreenResult(
                id: actor.id,
                displayName: actor.displayName,
                handle: actor.handle,
                scores: scores
            ))
        }
        results = output.sorted { $0.isRisky && !$1.isRisky }
        isRunning = false
    }
}

#Preview {
    AIBatchScreenView(actors: [
        ScreenableActor(id: "1", displayName: "Test User", handle: "test.bsky.social", description: nil),
        ScreenableActor(id: "2", displayName: "Spammer", handle: "spam.bsky.social", description: "Buy crypto now!"),
    ])
    .environmentObject(LocalizationManager.shared)
}
