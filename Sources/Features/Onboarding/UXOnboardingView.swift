import SwiftUI

// MARK: - UX Onboarding View

/// Three-step paged explainer for the app's account model: active account,
/// preferred search account, and internal lists.
///
/// Shown once on first launch after the main onboarding (`hasSeenOnboarding`
/// is set) and persisted under the UserDefaults key `hasSeenUXOnboarding`.
struct UXOnboardingView: View {
    /// Called when the user skips or finishes the explainer.
    let onFinish: () -> Void

    /// Currently visible page index.
    @State private var page = 0

    private struct Step: Identifiable {
        let id: Int
        let icon: String
        let tint: Color
        let titleKey: String
        let bodyKey: String
    }

    private let steps: [Step] = [
        Step(
            id: 0,
            icon: "person.crop.circle.badge.checkmark",
            tint: .skyPrimary,
            titleKey: "ux_onboarding.active.title",
            bodyKey: "ux_onboarding.active.body"
        ),
        Step(
            id: 1,
            icon: "magnifyingglass.circle",
            tint: .skyAccent,
            titleKey: "ux_onboarding.search.title",
            bodyKey: "ux_onboarding.search.body"
        ),
        Step(
            id: 2,
            icon: "list.bullet.rectangle",
            tint: .successGreen,
            titleKey: "ux_onboarding.internal.title",
            bodyKey: "ux_onboarding.internal.body"
        ),
    ]

    /// Whether the last page is visible.
    private var isLastPage: Bool {
        page >= steps.count - 1
    }

    // MARK: - Body

    var body: some View {
        ZStack {
            background
                .ignoresSafeArea()

            VStack(spacing: 8) {
                HStack {
                    Spacer()
                    Button(loc("ux_onboarding.skip")) {
                        finish()
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .accessibilityLabel(loc("ux_onboarding.skip"))
                    .accessibilityIdentifier("ux-onboarding-skip")
                }
                .padding(.horizontal, 8)
                .padding(.top, 8)

                TabView(selection: $page) {
                    ForEach(steps) { step in
                        stepCard(step)
                            .tag(step.id)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .always))
                .indexViewStyle(.page(backgroundDisplayMode: .always))

                Button {
                    advance()
                } label: {
                    Text(isLastPage ? loc("ux_onboarding.get_started") : loc("ux_onboarding.continue"))
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding()
                }
                .glassProminentButton()
                .padding(.horizontal)
                .padding(.bottom, 12)
                .accessibilityIdentifier("ux-onboarding-continue")
            }
        }
    }

    // MARK: - Private Helpers

    /// A single step card.
    private func stepCard(_ step: Step) -> some View {
        VStack(spacing: 20) {
            Spacer(minLength: 0)

            Image(systemName: step.icon)
                .font(.system(size: 56, weight: .semibold))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(step.tint)
                .accessibilityHidden(true)

            Text(loc(step.titleKey))
                .font(.title2.weight(.bold))
                .multilineTextAlignment(.center)
                .foregroundStyle(.primary)

            Text(loc(step.bodyKey))
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 0)
        }
        .padding(28)
        .frame(maxWidth: .infinity)
        .glassBackground(
            in: RoundedRectangle(cornerRadius: 24, style: .continuous),
            opaqueFallback: Color(uiColor: .secondarySystemBackground)
        )
        .padding(.horizontal, 20)
        .padding(.bottom, 32)
    }

    /// Moves to the next step, or finishes on the last page.
    private func advance() {
        if isLastPage {
            finish()
        } else {
            AppHaptics.selection()
            withAnimation(.snappy(duration: 0.28)) {
                page += 1
            }
        }
    }

    /// Completes the explainer with a light confirmation haptic.
    private func finish() {
        AppHaptics.selection()
        onFinish()
    }

    /// Soft gradient backdrop behind the cards.
    private var background: some View {
        LinearGradient(
            colors: [
                Color.skyPrimary.opacity(0.18),
                Color(uiColor: .systemBackground),
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}

#Preview {
    UXOnboardingView {}
}
