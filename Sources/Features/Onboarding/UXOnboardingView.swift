import SwiftUI

// MARK: - UX Onboarding View

/// Two-step paged explainer for the app's account model: active account and
/// preferred search account.
///
/// Shown once on first launch after the main onboarding (`hasSeenOnboarding`
/// is set) and persisted under the UserDefaults key `hasSeenUXOnboarding`.
struct UXOnboardingView: View {
    /// Called when the user skips or finishes the explainer.
    let onFinish: () -> Void

    /// Currently visible page index.
    @State private var page = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
    ]

    /// Whether the last page is visible.
    private var isLastPage: Bool {
        page >= steps.count - 1
    }

    // MARK: - Body

    var body: some View {
        ZStack {
            Color.rulyxCanvas
                .ignoresSafeArea()

            VStack(spacing: 8) {
                HStack {
                    Spacer()
                    Button(loc("ux_onboarding.skip")) {
                        finish()
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(minHeight: 44)
                    .padding(.horizontal, 12)
                    .contentShape(Rectangle())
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
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.rulyxPrimary)
                .padding(.horizontal)
                .padding(.bottom, 12)
                .accessibilityIdentifier("ux-onboarding-continue")
            }
        }
    }

    // MARK: - Private Helpers

    /// A single step card.
    private func stepCard(_ step: Step) -> some View {
        VStack(spacing: RulyxSpacing.md) {
            Spacer(minLength: 0)

            RulyxIconTile(systemImage: step.icon, tint: step.tint, size: 56)

            Text(loc(step.titleKey))
                .font(.title2.weight(.bold))
                .multilineTextAlignment(.center)
                .foregroundStyle(.primary)

            Text(loc(step.bodyKey))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 0)
        }
        .padding(24)
        .frame(maxWidth: .infinity)
        .rulyxCard(cornerRadius: RulyxRadius.card, hasShadow: false)
        .padding(.horizontal, 20)
        .padding(.bottom, 32)
    }

    /// Moves to the next step, or finishes on the last page.
    private func advance() {
        if isLastPage {
            finish()
        } else {
            AppHaptics.selection()
            if reduceMotion {
                page += 1
            } else {
                withAnimation(.snappy(duration: 0.28)) {
                    page += 1
                }
            }
        }
    }

    /// Completes the explainer with a light confirmation haptic.
    private func finish() {
        AppHaptics.selection()
        onFinish()
    }
}

#Preview {
    UXOnboardingView {}
}
