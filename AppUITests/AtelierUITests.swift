import XCTest

/// Drives the whole creation flow against the offline demo provider and
/// saves a screenshot of each screen.
final class AtelierUITests: XCTestCase {
    private let shotsDirectory = "/tmp/atelier-shots"

    override func setUp() {
        continueAfterFailure = false
    }

    private func snap(_ name: String) {
        let screenshot = XCUIScreen.main.screenshot()
        try? FileManager.default.createDirectory(atPath: shotsDirectory, withIntermediateDirectories: true)
        try? screenshot.pngRepresentation.write(to: URL(fileURLWithPath: "\(shotsDirectory)/\(name).png"))
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testCreateEditAndRunAnApp() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestMode", "-AppleLanguages", "(fr)", "-AppleLocale", "fr_FR"]
        app.launch()

        // Home
        let prompt = app.descendants(matching: .any).matching(identifier: "homePrompt").firstMatch
        XCTAssertTrue(prompt.waitForExistence(timeout: 30))
        let tabs = app.segmentedControls.firstMatch
        XCTAssertTrue(app.staticTexts["Atelier IA"].exists)
        snap("01-accueil")

        // Settings
        app.buttons["settingsButton"].tap()
        XCTAssertTrue(app.navigationBars["Réglages"].waitForExistence(timeout: 10))
        snap("02-reglages")
        app.buttons["settingsDone"].tap()

        // Create an app
        prompt.tap()
        prompt.typeText("Un minuteur de concentration avec une liste de taches")
        snap("03-demande")
        app.buttons["sendButton"].firstMatch.tap()

        // The studio opens and the build is streamed.
        XCTAssertTrue(tabs.waitForExistence(timeout: 15))
        snap("04-creation")

        // When the app is delivered the studio switches to the preview.
        let webView = app.webViews.firstMatch
        XCTAssertTrue(webView.waitForExistence(timeout: 60))
        XCTAssertTrue(webView.staticTexts["Focus"].waitForExistence(timeout: 30))
        XCTAssertTrue(app.navigationBars["Focus"].waitForExistence(timeout: 10))
        // The page is in the accessibility tree before its first frame is painted.
        sleep(2)
        snap("05-apercu")

        // Conversation
        tabs.buttons["Discussion"].tap()
        XCTAssertTrue(app.buttons["versionChip"].waitForExistence(timeout: 10))
        snap("06-discussion")

        // Code
        tabs.buttons["Code"].tap()
        XCTAssertTrue(app.textViews.firstMatch.waitForExistence(timeout: 10))
        snap("07-code")

        // Ask for a change: the demo provider answers with a targeted edit.
        tabs.buttons["Discussion"].tap()
        let studioPrompt = app.descendants(matching: .any).matching(identifier: "studioPrompt").firstMatch
        XCTAssertTrue(studioPrompt.waitForExistence(timeout: 10))
        studioPrompt.tap()
        studioPrompt.typeText("Change la couleur principale")
        app.buttons["sendButton"].firstMatch.tap()
        // The new version is delivered and the studio returns to the preview.
        sleep(6)
        XCTAssertTrue(webView.waitForExistence(timeout: 60))
        snap("08-modification")
        tabs.buttons["Discussion"].tap()
        XCTAssertTrue(app.staticTexts["Version 2"].waitForExistence(timeout: 10))
        snap("08b-discussion-v2")

        // Full screen player
        app.buttons["playButton"].tap()
        XCTAssertTrue(app.buttons["closePlayer"].waitForExistence(timeout: 15))
        sleep(2)
        snap("09-plein-ecran")
        app.buttons["closePlayer"].tap()

        // Back to the library
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.staticTexts["Mes applications"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Focus"].waitForExistence(timeout: 10))
        snap("10-bibliotheque")
    }
}
