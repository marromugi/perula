import XCTest

/// Speaks into the field where one talks. What is made out is brought along, as a simulator hears nothing.
@MainActor final class DictationTests: XCTestCase {
  private let app = XCUIApplication()
  private var server: StubServer!

  override func setUp() async throws {
    continueAfterFailure = false
    server = try StubServer()
    app.launchEnvironment = [
      "PERULA_HOME": "1", "PERULA_SERVER": await server.start(), "PERULA_TOKEN": "made-up",
      "PERULA_FILES": "", "PERULA_SAID": "梅の庭|梅の庭は、いつすいてる。",
    ]
  }
  override func tearDown() async throws { server.stop() }

  func testWritesWhatIsSaidInJapanese() { speak("ja", start: "声で入力", send: "送る") }
  func testWritesWhatIsSaidInEnglish() { speak("en", start: "Speak", send: "Send") }

  private func speak(_ language: String, start: String, send: String) {
    app.launchArguments = [
      "-AppleLanguages", "(\(language))", "-AppleLocale", language == "ja" ? "ja_JP" : "en_US",
    ]
    app.launch()
    XCTAssertTrue(app.wordField.waitForExistence(timeout: 20))
    XCTAssertFalse(app.buttons[send].exists)
    shot("\(language)-dictation-empty")
    app.buttons[start].firstMatch.tap()
    // Nothing is sent before the person has read it.
    XCTAssertTrue(app.buttons[send].waitForExistence(timeout: 5))
    XCTAssertEqual(app.wordField.value as? String, "梅の庭は、いつすいてる。")
    shot("\(language)-dictation-said")
    app.buttons[send].tap()
    XCTAssertTrue(app.buttons[send].waitForNonExistence(timeout: 5))
    let said = NSPredicate(format: "label CONTAINS '梅の庭は、いつすいてる。'")
    XCTAssertTrue(
      app.descendants(matching: .any).matching(said).firstMatch.waitForExistence(timeout: 10))
  }
  private func shot(_ name: String) {
    let shot = XCTAttachment(screenshot: app.screenshot())
    (shot.name, shot.lifetime) = (name, .keepAlways)
    add(shot)
  }
}
