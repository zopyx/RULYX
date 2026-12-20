import Foundation

// MARK: - Localization String Helpers

@MainActor
extension String {
    /// Convenience accessor for localized strings with optional `{key}` replacements.
    static func localized(_ key: String, replacements: [String: String] = [:]) -> String {
        LocalizationManager.shared.localized(key).applyingLocalizationReplacements(replacements)
    }

    /// Replace `{key}` placeholders with the corresponding values.
    func applyingLocalizationReplacements(_ replacements: [String: String]) -> String {
        replacements.reduce(self) { partialResult, replacement in
            partialResult.replacingOccurrences(of: "{\(replacement.key)}", with: replacement.value)
        }
    }
}
