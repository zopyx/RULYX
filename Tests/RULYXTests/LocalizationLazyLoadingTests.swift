@testable import RULYX
import XCTest

/// Verifies the lazy bundle loading keeps the active language and English
/// fallback behaviour intact.
@MainActor
final class LocalizationLazyLoadingTests: XCTestCase {
    func testSwitchingLanguageDecodesBundleOnDemand() {
        let manager = LocalizationManager.shared
        let original = manager.currentLanguage
        defer { manager.currentLanguage = original }

        manager.currentLanguage = "de"
        let german = manager.localized("actions.block")
        XCTAssertFalse(german.isEmpty)
        XCTAssertNotEqual(german, "actions.block")

        manager.currentLanguage = "en"
        let english = manager.localized("actions.block")
        XCTAssertFalse(english.isEmpty)
        XCTAssertNotEqual(english, "actions.block")
    }

    func testUnknownKeyReturnsRawKey() {
        let manager = LocalizationManager.shared
        XCTAssertEqual(manager.localized("definitely.missing.key"), "definitely.missing.key")
    }
}
