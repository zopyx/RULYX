import SwiftUI

// MARK: - LockScreenView

/// A full-screen lock view displayed when the app is locked via `AppLockManager`.
/// Shows a biometric icon (Face ID / Touch ID / lock shield), descriptive text,
/// and an unlock button. Adapts messaging based on available biometrics.
struct LockScreenView: View {
    @EnvironmentObject private var appLockManager: AppLockManager
    @EnvironmentObject private var localizationManager: LocalizationManager

    // MARK: - Body

    var body: some View {
        VStack(spacing: RulyxSpacing.lg) {
            RulyxIconTile(systemImage: icon, tint: .skyPrimary, size: 72)
                .accessibilityHidden(true)

            VStack(spacing: RulyxSpacing.xs) {
                Text(title)
                    .font(.headline.weight(.semibold))
                    .multilineTextAlignment(.center)

                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 32)
            }

            if appLockManager.isAuthenticating {
                ProgressView()
                    .controlSize(.small)
                    .padding(.top, 4)
            } else {
                Button {
                    Task { await appLockManager.authenticate() }
                } label: {
                    Label(loc("lock_screen.unlock"), systemImage: icon)
                }
                .buttonStyle(.rulyxPrimary)
                .accessibilityLabel(loc("lock_screen.unlock"))
                .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.rulyxCanvas.ignoresSafeArea())
    }

    // MARK: - Private Helpers

    private var icon: String {
        switch appLockManager.biometricType {
        case .faceID: "faceid"
        case .touchID: "touchid"
        default: "lock.shield"
        }
    }

    private var title: String {
        switch appLockManager.biometricType {
        case .faceID: loc("lock_screen.face_id_title")
        case .touchID: loc("lock_screen.touch_id_title")
        default: loc("lock_screen.app_locked")
        }
    }

    private var subtitle: String {
        if appLockManager.isBiometricsAvailable {
            loc("lock_screen.biometric_subtitle").replacingOccurrences(of: "{biometric}", with: appLockManager.biometricLabel)
        } else {
            loc("lock_screen.biometric_unavailable")
        }
    }
}
