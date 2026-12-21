import SwiftUI

// MARK: - RULYX Design System

//
// Visual-only building blocks introduced by the UX overhaul (see
// docs/UX_REDESIGN_PROPOSAL.md). Everything here is additive and must keep the
// app's existing accessibility, Dynamic Type, RTL and Reduce Motion behaviour.

// MARK: - Surface Tokens

extension Color {
    /// Grouped canvas behind cards.
    static let rulyxCanvas = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.039, green: 0.043, blue: 0.055, alpha: 1.0)
            : UIColor(red: 0.949, green: 0.949, blue: 0.969, alpha: 1.0)
    })

    /// Card background sitting on the canvas.
    static let rulyxCard = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.082, green: 0.090, blue: 0.110, alpha: 1.0)
            : UIColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
    })

    /// Inset tile fill inside a card.
    static let rulyxInset = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.110, green: 0.122, blue: 0.149, alpha: 1.0)
            : UIColor(red: 0.957, green: 0.961, blue: 0.973, alpha: 1.0)
    })

    /// Hairline card border.
    static let rulyxCardBorder = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(white: 1.0, alpha: 0.07)
            : UIColor(white: 0.24, alpha: 0.08)
    })

    /// Hairline separator inside cards.
    static let rulyxSeparator = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(white: 1.0, alpha: 0.07)
            : UIColor(red: 0.906, green: 0.910, blue: 0.925, alpha: 1.0)
    })
}

// MARK: - Card Style

/// The shared card recipe: card surface, radius 18, hairline border, soft two-layer shadow.
/// Applied *after* layout/padding modifiers so it only paints the chrome.
struct RulyxCardModifier: ViewModifier {
    var cornerRadius: CGFloat = 18
    var hasShadow: Bool = true

    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .background(Color.rulyxCard, in: shape)
            .overlay(shape.stroke(Color.rulyxCardBorder, lineWidth: 1))
            .shadow(
                color: .black.opacity(colorScheme == .dark ? 0.35 : 0.05),
                radius: hasShadow ? 10 : 0,
                x: 0,
                y: hasShadow ? 6 : 0
            )
    }
}

extension View {
    /// The shared RULYX card chrome (no padding is applied — layout padding stays with the caller).
    func rulyxCard(cornerRadius: CGFloat = 18, hasShadow: Bool = true) -> some View {
        modifier(RulyxCardModifier(cornerRadius: cornerRadius, hasShadow: hasShadow))
    }
}

// MARK: - Icon Tile

/// Rounded square tile holding a tinted SF Symbol — the shared leading element of rows and metrics.
struct RulyxIconTile: View {
    let systemImage: String
    var tint: Color = .skyPrimary
    var size: CGFloat = 34

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: max(13, size * 0.53), weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(tint.opacity(0.13), in: RoundedRectangle(cornerRadius: size * 0.32, style: .continuous))
            .accessibilityHidden(true)
    }
}

// MARK: - Pill

/// Small capsule badge for counts, state and labels.
struct RulyxPill: View {
    enum Tone {
        case accent, neutral, red, orange, green, purple

        var foreground: Color {
            switch self {
            case .accent: .skyPrimary
            case .neutral: .secondary
            case .red: .errorRed
            case .orange: .warningOrange
            case .green: .successGreen
            case .purple: .skyPurple
            }
        }

        var background: Color {
            switch self {
            case .accent: .skyPrimary.opacity(0.13)
            case .neutral: Color.rulyxInset
            case .red: Color.errorRed.opacity(0.13)
            case .orange: Color.warningOrange.opacity(0.14)
            case .green: Color.successGreen.opacity(0.14)
            case .purple: Color.skyPurple.opacity(0.14)
            }
        }
    }

    let text: String
    var tone: Tone = .accent
    var systemImage: String?

    var body: some View {
        HStack(spacing: 4) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.caption2.weight(.bold))
                    .accessibilityHidden(true)
            }
            Text(text)
                .font(.caption2.weight(.semibold))
                .lineLimit(1)
        }
        .foregroundStyle(tone.foreground)
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(tone.background, in: Capsule())
    }
}

// MARK: - Press Feedback

/// Subtle press feedback for tappable cards and rows. No-op when Reduce Motion is on.
struct RulyxPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
            .opacity(configuration.isPressed ? 0.92 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == RulyxPressStyle {
    static var rulyxPress: RulyxPressStyle { RulyxPressStyle() }
}

// MARK: - Section Header

/// Shared section header: secondary semibold title, optional count pill, optional info button,
/// optional trailing action (for example the plus button on list sections).
struct RulyxSectionHeader<Trailing: View>: View {
    let title: String
    var count: Int?
    var helpAction: (() -> Void)?
    @ViewBuilder var trailing: () -> Trailing

    init(
        _ title: String,
        count: Int? = nil,
        helpAction: (() -> Void)? = nil,
        @ViewBuilder trailing: @escaping () -> Trailing
    ) {
        self.title = title
        self.count = count
        self.helpAction = helpAction
        self.trailing = trailing
    }

    var body: some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .textCase(nil)
            if let helpAction {
                Button(action: helpAction) {
                    Image(systemName: "info.circle.fill")
                        .font(.footnote)
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(title)
            }
            if let count {
                Text("\(count)")
                    .font(.caption2.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(Color.skyPrimary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Color.skyPrimary.opacity(0.12), in: Capsule())
            }
            Spacer(minLength: 0)
            trailing()
        }
    }
}

extension RulyxSectionHeader where Trailing == EmptyView {
    init(_ title: String, count: Int? = nil, helpAction: (() -> Void)? = nil) {
        self.init(title, count: count, helpAction: helpAction, trailing: { EmptyView() })
    }
}

// MARK: - Metric Cell

/// One cell of the 2×2 relationship metric card.
struct RulyxMetricCell: View {
    let systemImage: String
    let tint: Color
    let label: String
    let value: String?
    var isLoading: Bool = false
    var showBottomDivider: Bool = false
    var showTrailingDivider: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                RulyxIconTile(systemImage: systemImage, tint: tint, size: 26)
                Text(label)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.bold))
                    .flipsForRightToLeftLayoutDirection(true)
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            if isLoading {
                ProgressView()
                    .controlSize(.small)
                    .frame(height: 30)
            } else {
                Text(value ?? "–")
                    .font(.title3.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(tint == .skyPrimary ? .primary : tint)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottom) {
            if showBottomDivider {
                Rectangle().fill(Color.rulyxSeparator).frame(height: 1)
            }
        }
        .overlay(alignment: .trailing) {
            if showTrailingDivider {
                Rectangle().fill(Color.rulyxSeparator).frame(width: 1)
            }
        }
    }
}
