import XCTest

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

    func testLaunch() {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.staticTexts["Atelier IA"].waitForExistence(timeout: 20))
        snap("00-launch")
    }
}
