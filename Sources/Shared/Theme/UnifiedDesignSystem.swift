import SwiftUI

// MARK: - Unified Design System (Phase 1)

// Implementation of `docs/UNIFIED_DESIGN_GUIDE.md`.
// Additive foundation tokens and components used by redesigned screens. Existing screens keep
// their current styling until they are migrated screen-by-screen (Phase 3); nothing here
// changes behaviour, localization keys or accessibility identifiers.

// MARK: - Tokens

/// Spacing scale (4 pt grid).
enum RulyxSpacing {
    static let xxs: CGFloat = 4
    static let xs: CGFloat = 6
    static let sm: CGFloat = 8
    static let md: CGFloat = 12
    static let lg: CGFloat = 16
    static let xl: CGFloat = 24
}

/// Corner radii used across the redesigned surfaces.
enum RulyxRadius {
    static let card: CGFloat = 12
    static let button: CGFloat = 10
    static let hero: CGFloat = 14
    static let chip: CGFloat = 999
}

/// Animation timing. Respect Reduce Motion at the call site where the value is used.
enum RulyxMotion {
    static let press: Animation = .easeOut(duration: 0.12)
    static let standard: Animation = .easeInOut(duration: 0.22)
    static let undoSpring: Animation = .spring(response: 0.28, dampingFraction: 0.72)
}

// MARK: - Hero Strip

/// One per screen. Gradient background, white text, leading glyph tile and a large rounded
/// number. Purely informational — never place controls inside it.
struct RulyxHeroStrip: View {
    let value: String
    let label: String
    var systemImage: String = "list.bullet.rectangle.portrait.fill"
    /// Optional progress caption shown beneath the label while work is running.
    var progressText: String?
    /// Shows a spinner on the trailing edge while loading.
    var isLoading: Bool = false

    @ScaledMetric(relativeTo: .subheadline) private var glyphSize: CGFloat = 34

    private var gradient: LinearGradient {
        LinearGradient(
            colors: [Color.skyPrimary, Color.skyAccent],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    var body: some View {
        HStack(spacing: RulyxSpacing.md) {
            Image(systemName: systemImage)
                .font(.system(size: glyphSize * 0.5, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: glyphSize, height: glyphSize)
                .background(.white.opacity(0.18), in: RoundedRectangle(cornerRadius: glyphSize * 0.28, style: .continuous))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 0) {
                Text(value)
                    .font(.system(size: 22, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Text(label)
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.85))
                    .lineLimit(1)
                if let progressText {
                    Text(progressText)
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.75))
                        .monospacedDigit()
                        .lineLimit(1)
                }
            }

            Spacer(minLength: RulyxSpacing.xxs)

            if isLoading {
                ProgressView()
                    .controlSize(.small)
                    .tint(.white)
                    .accessibilityLabel(label)
            }
        }
        .padding(.horizontal, RulyxSpacing.md + 2)
        .padding(.vertical, RulyxSpacing.sm + 2)
        .background(gradient, in: RoundedRectangle(cornerRadius: RulyxRadius.hero, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label): \(value)")
    }
}

// MARK: - Banner

/// Inline notice banner (info, success, warning, error) with an optional single action.
/// Non-blocking replacement for alerts and error modals.
struct RulyxBanner: View {
    enum Style {
        case info, success, warning, error

        var tint: Color {
            switch self {
            case .info: .skyPrimary
            case .success: .successGreen
            case .warning: .warningOrange
            case .error: .errorRed
            }
        }

        var symbol: String {
            switch self {
            case .info: "info.circle.fill"
            case .success: "checkmark.circle.fill"
            case .warning: "exclamationmark.triangle.fill"
            case .error: "exclamationmark.circle.fill"
            }
        }
    }

    let message: String
    var style: Style = .info
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        HStack(spacing: RulyxSpacing.xs) {
            Image(systemName: style.symbol)
                .font(.caption.weight(.semibold))
                .foregroundStyle(style.tint)
                .accessibilityHidden(true)
            Text(message)
                .font(.caption)
                .foregroundStyle(style.tint)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: RulyxSpacing.xxs)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(style.tint)
                    .buttonStyle(.plain)
                    .fixedSize()
            }
        }
        .padding(.horizontal, RulyxSpacing.md)
        .padding(.vertical, RulyxSpacing.xs + 1)
        .background(style.tint.opacity(0.11), in: RoundedRectangle(cornerRadius: RulyxRadius.button, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: RulyxRadius.button, style: .continuous)
                .strokeBorder(style.tint.opacity(0.28), lineWidth: 1)
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel(message)
    }
}

// MARK: - Dense List Row

/// Compact 40–44 pt list row: leading tinted icon tile, title, one-line subtitle and an
/// optional trailing value or count pill.
struct RulyxListRow: View {
    let title: String
    var subtitle: String?
    var systemImage: String = "list.bullet"
    var tint: Color = .skyPrimary
    /// Optional trailing value (count, state, date); rendered monospaced.
    var trailingValue: String?
    var trailingTint: Color = .skyPrimary
    var showsChevron: Bool = true
    /// Optional element rendered before the chevron (e.g. a custom pill).
    var trailing: AnyView?
    var isDestructive: Bool = false

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(
        title: String,
        subtitle: String? = nil,
        systemImage: String = "list.bullet",
        tint: Color = .skyPrimary,
        trailingValue: String? = nil,
        trailingTint: Color = .skyPrimary,
        showsChevron: Bool = true,
        isDestructive: Bool = false
    ) {
        self.title = title
        self.subtitle = subtitle
        self.systemImage = systemImage
        self.tint = tint
        self.trailingValue = trailingValue
        self.trailingTint = trailingTint
        self.showsChevron = showsChevron
        self.isDestructive = isDestructive
    }

    init(
        title: String,
        subtitle: String? = nil,
        systemImage: String = "list.bullet",
        tint: Color = .skyPrimary,
        showsChevron: Bool = true,
        @ViewBuilder trailing: () -> some View
    ) {
        self.init(
            title: title,
            subtitle: subtitle,
            systemImage: systemImage,
            tint: tint,
            showsChevron: showsChevron
        )
        self.trailing = AnyView(trailing())
    }

    var body: some View {
        HStack(spacing: RulyxSpacing.sm + 2) {
            RulyxIconTile(systemImage: systemImage, tint: isDestructive ? .errorRed : tint, size: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(isDestructive ? Color.errorRed : Color.primary)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: RulyxSpacing.xxs)
            if let trailing {
                trailing
            } else if let trailingValue {
                Text(trailingValue)
                    .font(.caption2.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(trailingTint)
                    .lineLimit(1)
            }
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .flipsForRightToLeftLayoutDirection(true)
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, RulyxSpacing.md)
        .padding(.vertical, RulyxSpacing.xs + 1)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Button Styles

/// Primary brand button: gradient fill with dark-on-accent text.
struct RulyxPrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Color(red: 0.02, green: 0.067, blue: 0.11))
            .frame(minHeight: 44)
            .padding(.horizontal, RulyxSpacing.lg)
            .background(
                LinearGradient.skyPrimaryGradient,
                in: RoundedRectangle(cornerRadius: RulyxRadius.button, style: .continuous)
            )
            .opacity(isEnabled ? (configuration.isPressed ? 0.85 : 1) : 0.5)
            .scaleEffect(configuration.isPressed && !reduceMotion && isEnabled ? 0.98 : 1)
            .animation(reduceMotion ? nil : RulyxMotion.press, value: configuration.isPressed)
    }
}

/// Secondary button: inset fill with hairline border.
struct RulyxSecondaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Color.primary)
            .frame(minHeight: 44)
            .padding(.horizontal, RulyxSpacing.lg)
            .background(
                Color.rulyxInset,
                in: RoundedRectangle(cornerRadius: RulyxRadius.button, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: RulyxRadius.button, style: .continuous)
                    .strokeBorder(Color.rulyxCardBorder, lineWidth: 1)
            )
            .opacity(isEnabled ? (configuration.isPressed ? 0.85 : 1) : 0.5)
            .scaleEffect(configuration.isPressed && !reduceMotion && isEnabled ? 0.98 : 1)
            .animation(reduceMotion ? nil : RulyxMotion.press, value: configuration.isPressed)
    }
}

/// Destructive button: error wash with error text and border.
struct RulyxDangerButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Color.errorRed)
            .frame(minHeight: 44)
            .padding(.horizontal, RulyxSpacing.lg)
            .background(
                Color.errorRed.opacity(0.12),
                in: RoundedRectangle(cornerRadius: RulyxRadius.button, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: RulyxRadius.button, style: .continuous)
                    .strokeBorder(Color.errorRed.opacity(0.32), lineWidth: 1)
            )
            .opacity(isEnabled ? (configuration.isPressed ? 0.85 : 1) : 0.5)
            .scaleEffect(configuration.isPressed && !reduceMotion && isEnabled ? 0.98 : 1)
            .animation(reduceMotion ? nil : RulyxMotion.press, value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == RulyxPrimaryButtonStyle {
    static var rulyxPrimary: RulyxPrimaryButtonStyle { RulyxPrimaryButtonStyle() }
}

extension ButtonStyle where Self == RulyxSecondaryButtonStyle {
    static var rulyxSecondary: RulyxSecondaryButtonStyle { RulyxSecondaryButtonStyle() }
}

extension ButtonStyle where Self == RulyxDangerButtonStyle {
    static var rulyxDanger: RulyxDangerButtonStyle { RulyxDangerButtonStyle() }
}
