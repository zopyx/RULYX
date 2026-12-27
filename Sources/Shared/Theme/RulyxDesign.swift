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

// MARK: - Count Pill

/// Compact tinted count pill for list rows: soft vertical gradient wash, hairline rim and a
/// monospaced number in the brand blue. Every list row uses the same tint (moderation lists,
/// regular lists and internal lists alike) so the badges read as one family; the surrounding
/// row's accessibility label already announces the count, so the pill itself is hidden from
/// accessibility.
struct RulyxCountPill: View {
    let count: Int
    var tint: Color = .skyPrimary

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let isDark = colorScheme == .dark
        Text("\(count)")
            .font(.caption.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(tint)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background {
                if reduceTransparency {
                    Capsule(style: .continuous).fill(tint.opacity(isDark ? 0.24 : 0.14))
                } else {
                    Capsule(style: .continuous).fill(
                        LinearGradient(
                            colors: [
                                tint.opacity(isDark ? 0.30 : 0.18),
                                tint.opacity(isDark ? 0.12 : 0.06),
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                }
            }
            .overlay {
                Capsule(style: .continuous)
                    .strokeBorder(tint.opacity(isDark ? 0.36 : 0.24), lineWidth: 0.5)
            }
            .accessibilityHidden(true)
    }
}

// MARK: - Icon Tile

/// Rounded square tile holding a tinted SF Symbol — the shared leading element of rows and lists.
/// Deliberately quiet: a soft tint wash, a hairline rim and a small hierarchical symbol. It reads
/// as a subtle colour cue next to a label instead of competing with it; the main screen's section
/// headers and metric labels don't use tiles at all. Falls back to a plain tint under Reduce
/// Transparency.
struct RulyxIconTile: View {
    let systemImage: String
    var tint: Color = .skyPrimary
    var size: CGFloat = 30

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    /// Grows the tile with Dynamic Type; capped at 1.4× so tiles never crowd their labels.
    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1

    private var scaledSize: CGFloat {
        size * min(max(scale, 1), 1.4)
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: scaledSize * 0.30, style: .continuous)
        let isDark = colorScheme == .dark
        ZStack {
            if reduceTransparency {
                shape.fill(tint.opacity(isDark ? 0.24 : 0.14))
            } else {
                shape.fill(
                    LinearGradient(
                        colors: [
                            tint.opacity(isDark ? 0.26 : 0.18),
                            tint.opacity(isDark ? 0.12 : 0.08),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                shape.strokeBorder(tint.opacity(isDark ? 0.32 : 0.22), lineWidth: 0.5)
            }
            Image(systemName: systemImage)
                .font(.system(size: max(12, scaledSize * 0.46), weight: .medium))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(tint)
        }
        .frame(width: scaledSize, height: scaledSize)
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
                        .foregroundStyle(.secondary)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(title)
                .accessibilityHint(loc("common.info.hint"))
            }
            if let count {
                Text("\(count)")
                    .font(.caption2.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(Color.skyPrimary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Color.skyPrimary.opacity(0.12), in: Capsule())
                    .lineLimit(1)
                    .fixedSize()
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

/// One cell of the 2×2 relationship metric card. Purely typographic — label, number, chevron —
/// so the number is the only element that draws the eye.
struct RulyxMetricCell: View {
    let label: String
    let value: String?
    var isLoading: Bool = false
    var showBottomDivider: Bool = false
    var showTrailingDivider: Bool = false

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var isAccessibilitySize: Bool {
        dynamicTypeSize.isAccessibilitySize
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Text(label)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(isAccessibilitySize ? 2 : 1)
                    .minimumScaleFactor(0.8)
                    .fixedSize(horizontal: false, vertical: true)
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
                    .accessibilityLabel(loc("state.loading"))
            } else {
                Text(value ?? "–")
                    .font(.title3.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .accessibilityLabel("\(label): \(value ?? "–")")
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
