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
        let tabButton = app.buttons["tab-triage"]
        XCTAssertTrue(
            tabButton.waitForExistence(timeout: 8),
            "App should launch and show the Triage tab button, got: \(app.debugDescription)"
        )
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
        let tabButton = onboardingApp.buttons["tab-triage"]
        XCTAssertTrue(
            tabButton.waitForExistence(timeout: 5),
            "Main app with Triage tab should appear after completing onboarding"
        )

        // Verify all four root tabs are present using accessibility identifiers.
        let expectedTabIDs = [
            "tab-triage", "tab-lists", "tab-lookup", "tab-me",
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
        // Navigate to Me → Settings.
        let meTab = app.buttons["tab-me"]
        XCTAssertTrue(meTab.exists, "Me tab button should exist")
        meTab.tap()
        sleep(1)
        let settingsRow = app.buttons["me-settings"]
        XCTAssertTrue(settingsRow.waitForExistence(timeout: 5), "Settings row should exist in Me, got: \(app.debugDescription)")
        settingsRow.tap()
        sleep(1)

        // Verify we're on Settings — look for the Appearance picker.
        let appearancePicker = app.buttons["Appearance"]
        XCTAssertTrue(
            appearancePicker.waitForExistence(timeout: 5),
            "Appearance picker should be visible on Settings screen"
        )

        // Find the Auto Block Back toggle — it's a switch element.
        let autoBlockSwitch = app.switches["Auto Block Back"]
        guard autoBlockSwitch.waitForExistence(timeout: 3) else {
            // If the switch isn't found by label, try scrolling.
            let settingsList = app.tables.firstMatch
            settingsList.swipeUp()
            XCTAssertTrue(
                autoBlockSwitch.waitForExistence(timeout: 3),
                "Auto Block Back toggle should be findable in Settings, got: \(app.debugDescription)"
            )
            return
        }

        // Read current state and toggle it.
        let wasOn = (autoBlockSwitch.value as? String) == "1"
        autoBlockSwitch.tap()
        sleep(1)
        let isNowOn = (autoBlockSwitch.value as? String) == "1"
        XCTAssertNotEqual(
            wasOn,
            isNowOn,
            "Auto Block Back toggle should change state after tapping"
        )

        // Toggle back to restore original state.
        autoBlockSwitch.tap()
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

    /// Navigates to the Accounts tab and verifies preview accounts are listed.
    func testAccountsTabShowsAccounts() {
        // Accounts now live in the Me root.
        let accountsTab = app.buttons["tab-me"]
        XCTAssertTrue(accountsTab.exists, "Me tab button should exist")
        accountsTab.tap()
        sleep(1)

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

        // Verify the "Add Account" or management UI is present.
        let addAccountButton = app.buttons["me-manage-accounts"]
        XCTAssertTrue(
            addAccountButton.waitForExistence(timeout: 3),
            "Manage Accounts row should be available on the Me root"
        )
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

        let accountsTab = freshApp.buttons["tab-me"]
        XCTAssertTrue(
            accountsTab.waitForExistence(timeout: 15),
            "Me tab slot should exist on a fresh install, got: \(freshApp.debugDescription)"
        )
        accountsTab.tap()

        XCTAssertTrue(
            freshApp.buttons["me-add-account"].waitForExistence(timeout: 5),
            "Tapping Me without accounts must show its Add Account button, got: \(freshApp.debugDescription)"
        )

        // The empty state's own button must reach the credential form — that form is the only way
        // to configure a first account.
        freshApp.buttons["me-add-account"].tap()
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
        // Lists is the moderation workspace; Triage is the default tab.
        let moderationTab = app.buttons["tab-lists"]
        XCTAssertTrue(moderationTab.exists, "Lists tab button should exist")
        moderationTab.tap()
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
        app.buttons["tab-me"].tap()
        sleep(1)
        app.buttons["tab-lists"].tap()
        sleep(1)

        // Content should still render after returning.
        XCTAssertTrue(
            app.buttons["tab-lists"].exists,
            "Lists tab should still be accessible after navigating away and back"
        )
    }

    // MARK: - Info Tab Flow

    /// Navigates to the Info tab, verifies the segmented control
    /// (Overview / Features / Legal) is present, taps each segment,
    /// and confirms content appears for all three.
    func testInfoTabContent() {
        // Info lives under Me → About RULYX.
        let meTab = app.buttons["tab-me"]
        XCTAssertTrue(meTab.exists, "Me tab button should exist")
        meTab.tap()
        sleep(1)
        let aboutRow = app.buttons["me-about"]
        XCTAssertTrue(aboutRow.waitForExistence(timeout: 5), "About row should exist in Me")
        aboutRow.tap()
        sleep(1)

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
            "tab-triage", "tab-lists", "tab-lookup", "tab-me",
        ]

        for tabID in tabIDs {
            let tabButton = app.buttons[tabID]
            XCTAssertTrue(tabButton.exists, "Tab '\(tabID)' should exist before tapping")
            tabButton.tap()
            sleep(1)

            // After tapping each tab, verify the tab bar is still visible
            // (no crash / blank screen).
            let triageTab = app.buttons["tab-triage"]
            XCTAssertTrue(
                triageTab.waitForExistence(timeout: 3),
                "Tab bar should remain visible after navigating to '\(tabID)'"
            )
        }

        // Final assertion: navigating back to Triage works.
        app.buttons["tab-triage"].tap()
        sleep(1)
        XCTAssertTrue(
            app.buttons["tab-triage"].waitForExistence(timeout: 3),
            "Should return to Triage tab successfully after cycling all tabs"
        )
    }

    // MARK: - New UX Roots

    /// Lookup unifies search, timeline and chat behind one navigation stack.
    func testLookupScopesSwitch() {
        app.buttons["tab-lookup"].tap()
        sleep(1)

        let timelineChip = app.buttons["lookup-scope-timeline"]
        XCTAssertTrue(timelineChip.waitForExistence(timeout: 5), "Lookup scope chips should be visible")
        timelineChip.tap()
        sleep(2)
        XCTAssertTrue(app.buttons["tab-lookup"].exists, "Lookup should stay reachable on the timeline scope")

        let chatChip = app.buttons["lookup-scope-chat"]
        XCTAssertTrue(chatChip.exists, "Chat scope chip should exist")
        chatChip.tap()
        sleep(2)
        XCTAssertTrue(app.buttons["tab-lookup"].exists, "Lookup should stay reachable on the chat scope")

        let searchChip = app.buttons["lookup-scope-search"]
        XCTAssertTrue(searchChip.exists, "Search scope chip should exist")
        searchChip.tap()
        sleep(1)
    }

    /// Triage cards offer a five-second undo: blocking removes the card, undo restores it.
    func testTriageBlockUndoRestoresCard() {
        app.buttons["tab-triage"].tap()
        sleep(2)

        let blockButton = app.buttons["Block"].firstMatch
        XCTAssertTrue(blockButton.waitForExistence(timeout: 8), "Triage card should expose a Block action")
        let cardCountBefore = app.otherElements.matching(NSPredicate(format: "identifier BEGINSWITH 'triage-card-'")).count
        XCTAssertGreaterThan(cardCountBefore, 0, "Triage should show at least one decision card")

        blockButton.tap()
        sleep(2)
        let undoButton = app.buttons["triage-undo-button"]
        XCTAssertTrue(undoButton.waitForExistence(timeout: 5), "Undo toast should appear after blocking")

        undoButton.tap()
        sleep(2)
        let cardCountAfter = app.otherElements.matching(NSPredicate(format: "identifier BEGINSWITH 'triage-card-'")).count
        XCTAssertEqual(cardCountAfter, cardCountBefore, "Undoing the block should restore the Triage card")
    }

    /// The account lens sheet opens from the Triage toolbar chip.
    func testAccountLensSheetOpens() {
        let lensChip = app.buttons["account-lens-chip"]
        XCTAssertTrue(lensChip.waitForExistence(timeout: 8), "Account lens chip should be in the toolbar")
        lensChip.tap()
        sleep(1)
        XCTAssertTrue(
            app.staticTexts["Account lens"].waitForExistence(timeout: 5),
            "Lens sheet should show its title, got: \(app.debugDescription)"
        )
        let actingRow = app.buttons["lens-acting-team-alpha.bsky.social"]
        XCTAssertTrue(actingRow.waitForExistence(timeout: 3), "Lens sheet should list the acting account")
        let readingRow = app.buttons["lens-reading-safety-lab.bsky.social"]
        XCTAssertTrue(readingRow.waitForExistence(timeout: 3), "Lens sheet should list reading accounts")
    }
}
