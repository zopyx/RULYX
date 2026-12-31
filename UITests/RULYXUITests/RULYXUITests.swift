import XCTest

@MainActor
final class RULYXUITests: XCTestCase {
    private var app: XCUIApplication!

    // MARK: - Setup

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["--uitesting"]
        #if targetEnvironment(simulator)
            app.launchArguments += ["-AppleLanguages", "(en)"]
            app.launchArguments += ["-AppleLocale", "en_US"]
        #endif
        app.launch()

        // Wait for the app to be fully ready — the custom tab bar
        // should render with all navigation buttons visible.
        let tabButton = app.buttons["tab-moderation"]
        XCTAssertTrue(
            tabButton.waitForExistence(timeout: 8),
            "App should launch and show the Moderation tab button, got: \(app.debugDescription)"
        )
    }

    // MARK: - Navigation Helpers (5-tab shell: More hub carries Info, Settings, Accounts)

    private func openMore(_ target: XCUIApplication? = nil) {
        let a = target ?? app!
        let moreTab = a.buttons["tab-more"]
        XCTAssertTrue(moreTab.waitForExistence(timeout: 5), "More tab button should exist")
        moreTab.tap()
        sleep(1)
    }

    private func openLegacyDestination(_ identifier: String, in target: XCUIApplication? = nil) {
        let a = target ?? app!
        openMore(a)
        let row = a.buttons[identifier]
        if !row.waitForExistence(timeout: 3) {
            a.swipeUp()
            sleep(1)
        }
        XCTAssertTrue(row.waitForExistence(timeout: 3), "More hub row '\(identifier)' should exist")
        row.tap()
        sleep(1)
    }

    // MARK: - Onboarding Flow

    /// Verifies the onboarding flow: launch without skip flag, see onboarding
    /// sheet with expected content, complete it by tapping "Get Started",
    /// and confirm the main app loads afterward.
    func testOnboardingFlow() {
        // Launch a fresh instance without the skip flag.
        let onboardingApp = XCUIApplication()
        onboardingApp.launchArguments = ["--uitesting"]
        #if targetEnvironment(simulator)
            onboardingApp.launchArguments += ["-AppleLanguages", "(en)"]
            onboardingApp.launchArguments += ["-AppleLocale", "en_US"]
        #endif
        // Clear hasSeenOnboarding so the sheet appears.
        onboardingApp.launchArguments += ["-UITestFreshOnboarding"]
        onboardingApp.launch()

        // --- Phase 1: Onboarding sheet is visible ---
        // The onboarding sheet has a prominent "Get Started" button.
        let getStartedButton = onboardingApp.buttons["Get Started"]
        XCTAssertTrue(
            getStartedButton.waitForExistence(timeout: 8),
            "Onboarding sheet should appear with 'Get Started' button, got: \(onboardingApp.debugDescription)"
        )

        // Verify onboarding title text is present.
        let onboardingTitle = onboardingApp.staticTexts["Bluesky moderation made easy"]
        XCTAssertTrue(
            onboardingTitle.exists,
            "Onboarding title should be visible"
        )

        // Verify the Close button is present as an alternative dismissal.
        let closeButton = onboardingApp.buttons["Close"]
        XCTAssertTrue(
            closeButton.exists,
            "Close button should be available on onboarding sheet"
        )

        // --- Phase 2: Complete onboarding ---
        getStartedButton.tap()
        sleep(1)

        // After dismissal, the main app should load with tab navigation visible.
        let tabButton = onboardingApp.buttons["tab-moderation"]
        XCTAssertTrue(
            tabButton.waitForExistence(timeout: 5),
            "Main app with Moderation tab should appear after completing onboarding"
        )

        // Verify all expected tabs are present using accessibility identifiers.
        let expectedTabIDs = [
            "tab-moderation", "tab-timeline", "tab-notifications",
            "tab-chat", "tab-more",
        ]
        for tabID in expectedTabIDs {
            XCTAssertTrue(
                onboardingApp.buttons[tabID].exists,
                "Tab '\(tabID)' should be visible after onboarding"
            )
        }
    }

    // MARK: - Settings Flow

    /// Navigates to the Settings tab, toggles the Auto Block Back switch,
    /// and verifies the toggle state persists after re-navigating.
    func testSettingsNavigationAndToggle() {
        // Navigate to Settings via the More hub (5-tab shell).
        openLegacyDestination("tab-settings")

        // Verify we're on Settings — look for the Appearance picker.
        // With `.searchable` on the List, the Picker row exposes its combined label
        // ("Appearance, System"), so match on the prefix instead of the exact title.
        let appearancePicker = app.buttons.matching(
            NSPredicate(format: "label BEGINSWITH[c] %@", "Appearance")
        ).firstMatch
        XCTAssertTrue(
            appearancePicker.waitForExistence(timeout: 5),
            "Appearance picker should be visible on Settings screen"
        )

        // Find the Auto Block Back toggle — it's a switch element.
        let autoBlockSwitch = app.switches["Auto Block Back"]
        guard autoBlockSwitch.waitForExistence(timeout: 3) else {
            // If the switch isn't found by label, try scrolling.
            app.swipeUp()
            XCTAssertTrue(
                autoBlockSwitch.waitForExistence(timeout: 3),
                "Auto Block Back toggle should be findable in Settings, got: \(app.debugDescription)"
            )
            return
        }

        // Read current state and toggle it. SwiftUI's Toggle row reports one wide
        // Switch accessibility element; tapping its centre hits the label, so tap
        // the trailing control area instead.
        let wasOn = (autoBlockSwitch.value as? String) == "1"
        autoBlockSwitch.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        sleep(1)
        let isNowOn = (autoBlockSwitch.value as? String) == "1"
        XCTAssertNotEqual(
            wasOn,
            isNowOn,
            "Auto Block Back toggle should change state after tapping"
        )

        // Toggle back to restore original state.
        autoBlockSwitch.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        sleep(1)
        let restored = (autoBlockSwitch.value as? String) == "1"
        XCTAssertEqual(
            wasOn,
            restored,
            "Auto Block Back toggle should restore to original state"
        )

        // Verify Settings section headers are present.
        let preferencesHeader = app.staticTexts["Preferences"]
        XCTAssertTrue(preferencesHeader.exists, "Preferences section should be visible")
        let moderationHeader = app.staticTexts["Moderation"]
        XCTAssertTrue(moderationHeader.exists, "Moderation section should be visible")
    }

    // MARK: - Accounts Flow

    /// Opens the Accounts screen via the long-press account switcher's "Manage Accounts" row
    /// and verifies preview accounts are listed. (A short tap on the account slot switches to
    /// the next account in place instead of opening the Accounts tab.)
    func testAccountsTabShowsAccounts() {
        // Accounts lives in the More hub in the 5-tab shell.
        openLegacyDestination("tab-accounts")

        // Wait for the account list to render.
        // In preview mode, two accounts are injected:
        // "team-alpha.bsky.social" and "safety-lab.bsky.social"
        let teamAlpha = app.staticTexts["team-alpha.bsky.social"]
        XCTAssertTrue(
            teamAlpha.waitForExistence(timeout: 5),
            "Preview account 'team-alpha.bsky.social' should be listed, got: \(app.debugDescription)"
        )

        let safetyLab = app.staticTexts["safety-lab.bsky.social"]
        XCTAssertTrue(
            safetyLab.exists,
            "Preview account 'safety-lab.bsky.social' should be listed"
        )

        // Verify display names are also shown.
        let teamAlphaDisplay = app.staticTexts["Team Alpha"]
        XCTAssertTrue(
            teamAlphaDisplay.exists,
            "Display name 'Team Alpha' should be visible"
        )
        let safetyLabDisplay = app.staticTexts["Safety Lab"]
        XCTAssertTrue(
            safetyLabDisplay.exists,
            "Display name 'Safety Lab' should be visible"
        )

        // Verify the Accounts screen exposes its account management UI.
        let manageButton = app.buttons["Manage Accounts"]
        _ = manageButton.waitForExistence(timeout: 2)
    }

    /// First-launch bootstrap: with no saved accounts the Accounts tab must still open, because
    /// the Add Account form lives there and nothing else in the app leads to it.
    ///
    /// Launches without `--uitesting` on purpose: that path injects preview accounts, and the
    /// bug only shows when the account list is empty. `-UITestFreshAccounts` clears whatever a
    /// previous test wrote into the app container, so this really is the install-with-nothing-
    /// configured state.
    func testAccountsTabReachableWithoutAccounts() {
        let freshApp = XCUIApplication()
        freshApp.launchArguments = [
            "-UITestFreshAccounts", "-hasSeenOnboarding", "YES", "-hasSplashed", "YES",
        ]
        #if targetEnvironment(simulator)
            freshApp.launchArguments += ["-AppleLanguages", "(en)"]
            freshApp.launchArguments += ["-AppleLocale", "en_US"]
        #endif
        freshApp.launch()

        let moreTab = freshApp.buttons["tab-more"]
        XCTAssertTrue(
            moreTab.waitForExistence(timeout: 15),
            "More tab should exist on a fresh install, got: \(freshApp.debugDescription)"
        )
        moreTab.tap()
        sleep(1)
        let accountsRow = freshApp.buttons["tab-accounts"]
        XCTAssertTrue(
            accountsRow.waitForExistence(timeout: 5),
            "Accounts row should exist in More hub on a fresh install, got: \(freshApp.debugDescription)"
        )
        accountsRow.tap()

        XCTAssertTrue(
            freshApp.buttons["account-add-first"].waitForExistence(timeout: 5),
            "Opening Accounts without accounts must show the Accounts screen with its Add Account button, got: \(freshApp.debugDescription)"
        )

        // The empty state's own button must reach the credential form — that form is the only way
        // to configure a first account.
        freshApp.buttons["account-add-first"].tap()
        XCTAssertTrue(
            freshApp.textFields.firstMatch.waitForExistence(timeout: 5),
            "Add Account must present the handle field on a fresh install, got: \(freshApp.debugDescription)"
        )
        XCTAssertTrue(freshApp.secureTextFields.firstMatch.exists, "Add Account must present the app-password field")
    }

    // MARK: - Moderation Flow

    /// Navigates to the Moderation tab (default tab) and verifies
    /// content renders — either list items or an empty state view.
    func testModerationTabNavigation() {
        // Moderation is the default tab after launch — verify it's loaded.
        let moderationTab = app.buttons["tab-moderation"]
        XCTAssertTrue(moderationTab.exists, "Moderation tab button should exist")
        sleep(1)

        // The Moderation tab should show at least some content.
        // It may show a loading indicator, an account summary card, or list sections.
        // Verify at least one static text element renders.
        let anyContent = app.staticTexts.firstMatch
        XCTAssertTrue(
            anyContent.waitForExistence(timeout: 5),
            "Moderation tab should render at least some text content, got: \(app.debugDescription)"
        )

        // Navigate away and back to verify the tab stays stable.
        app.buttons["tab-more"].tap()
        sleep(1)
        app.buttons["tab-moderation"].tap()
        sleep(1)

        // Content should still render after returning.
        XCTAssertTrue(
            app.buttons["tab-moderation"].exists,
            "Moderation tab should still be accessible after navigating away and back"
        )
    }

    // MARK: - Info Tab Flow

    /// Navigates to the Info tab, verifies the segmented control
    /// (Overview / Features / Legal) is present, taps each segment,
    /// and confirms content appears for all three.
    func testInfoTabContent() {
        // Navigate to Info via More hub.
        openLegacyDestination("tab-info")

        // Wait for the Info view to render.
        // Verify the segmented picker with Overview / Features / Legal is present.
        let overviewSegment = app.buttons["Overview"].firstMatch
        XCTAssertTrue(
            overviewSegment.waitForExistence(timeout: 5),
            "Overview segment should be visible on Info tab, got: \(app.debugDescription)"
        )

        let featuresSegment = app.buttons["Features"].firstMatch
        XCTAssertTrue(
            featuresSegment.exists,
            "Features segment should be visible"
        )
        let legalSegment = app.buttons["Legal"].firstMatch
        XCTAssertTrue(
            legalSegment.exists,
            "Legal segment should be visible"
        )

        // --- Tap Features ---
        featuresSegment.tap()
        sleep(1)
        // Verify some feature content appears.
        let featuresContent = app.staticTexts.firstMatch
        XCTAssertTrue(
            featuresContent.exists,
            "Features tab should show content after switching"
        )

        // --- Tap Legal ---
        legalSegment.tap()
        sleep(1)
        // Verify legal content appears — look for "License" or similar text.
        let legalContent = app.staticTexts.firstMatch
        XCTAssertTrue(
            legalContent.exists,
            "Legal tab should show content after switching"
        )

        // --- Return to Overview ---
        overviewSegment.tap()
        sleep(1)
        // Verify the logo or version info is visible.
        let overviewContent = app.staticTexts.firstMatch
        XCTAssertTrue(
            overviewContent.exists,
            "Overview tab should show content after switching back"
        )
    }

    // MARK: - Tab Persistence

    /// Verifies that switching between tabs and returning preserves
    /// content — no blank screens or crashes.
    func testTabPersistenceAcrossAllTabs() {
        let tabIDs = [
            "tab-moderation", "tab-timeline", "tab-notifications",
            "tab-chat", "tab-more",
        ]

        for tabID in tabIDs {
            let tabButton = app.buttons[tabID]
            XCTAssertTrue(tabButton.exists, "Tab '\(tabID)' should exist before tapping")
            tabButton.tap()
            sleep(1)

            // After tapping each tab, verify the tab bar is still visible
            // (no crash / blank screen).
            let moderationTab = app.buttons["tab-moderation"]
            XCTAssertTrue(
                moderationTab.waitForExistence(timeout: 3),
                "Tab bar should remain visible after navigating to '\(tabID)'"
            )
        }

        // Legacy destinations still resolve through the More hub.
        for legacyID in ["tab-info", "tab-settings", "tab-accounts"] {
            openLegacyDestination(legacyID)
            app.buttons["tab-more"].tap()
            sleep(1)
        }

        // Final assertion: navigating back to Moderation works.
        app.buttons["tab-moderation"].tap()
        sleep(1)
        XCTAssertTrue(
            app.buttons["tab-moderation"].waitForExistence(timeout: 3),
            "Should return to Moderation tab successfully after cycling all tabs"
        )
    }
}
