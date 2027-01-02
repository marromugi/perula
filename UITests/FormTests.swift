import XCTest

/// The look of a screen that Claude keeps, to fill again another time.
@MainActor final class FormTests: XCTestCase {
  private let app = XCUIApplication()
  private var server: StubServer!
  private var called = "点で比べる", goodFor = "候補を点で比べる時"

  override func setUp() async throws {
    continueAfterFailure = false
    server = try StubServer()
    app.launchEnvironment = [
      "PERULA_HOME": "1", "PERULA_SERVER": await server.start(), "PERULA_TOKEN": "made-up",
      "PERULA_FILES": "",
    ]
    app.launchArguments = [
      "-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP", "-maySend-words", "<true/>",
      "-maySend-collected-looked-up", "<true/>", "-maySend-records", "<true/>",
      "-maySend-todos", "<true/>", "-maySend-plans-in-talk", "<false/>",
    ]
    XCUIDevice.shared.appearance = .light
  }
  override func tearDown() async throws {
    XCUIDevice.shared.appearance = .light
    server.stop()
  }

  func testIsDroppedAndPutBack() {
    keep()
    shots("form-kept")
    tap(drop)
    shows("消した見せ方")
    XCTAssertFalse(drop.exists)
    shots("form-dropped")
    tap(app.buttons["元に戻す"].firstMatch)
    XCTAssertTrue(drop.comes(within: 5))
  }

  func testIsThereAfterTheAppOpensAgainAndIsFilledAnew() {
    keep()
    reopen()
    answer(["type": "forms"])
    XCTAssertTrue(drop.comes(within: 10))
    shows(goodFor)
    shots("form-listed")
    answer([
      "type": "form", "id": "f1",
      "tables": ["p": ["rows": [["name": "白い皿", "score": 3, "why": "軽い"]]]],
    ])
    shows("白い皿: 軽い")
    shots("form-filled")
  }

  func testStaysDroppedAfterTheAppOpensAgain() throws {
    keep()
    tap(drop)
    shows("消した見せ方")
    reopen()
    answer(["type": "forms"])
    shows("まだありません")
    let sent = try XCTUnwrap(server.sent(to: "/v1/turns").last)
    XCTAssertTrue(String(decoding: sent, as: UTF8.self).contains("残した見せ方はまだありません"))
  }

  func testFitsTheLargestWords() {
    app.launchArguments += [
      "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
    ]
    called = "候補を点の高い順に並べてひと目で比べる"
    goodFor = "いくつかの候補に点を付けて、どれがよいかを棒の長さで比べ、そのわけも下に並べて読みたい時。候補が二つから六つくらいで、どれにも同じ項目がそろっている時"
    keep()
    XCTAssertGreaterThanOrEqual(drop.frame.width, 44)
    XCTAssertGreaterThanOrEqual(drop.frame.height, 44)
    for _ in 0..<5 where !drop.isHittable { app.swipeUp(velocity: .slow) }
    shots("form-largest")
    tap(drop)
    shows("消した見せ方")
    shots("form-largest-dropped")
  }

  private var drop: XCUIElement { app.buttons["消す"].firstMatch }

  private func keep() {
    begin()
    answer([
      "type": "screen", "keep": ["name": called, "when": goodFor],
      "tables": [
        "p": [
          "rows": [
            ["name": "みなと食堂", "score": 4, "why": "席が多い"],
            ["name": "灯台グリル", "score": 5, "why": "海が見える"],
          ]
        ]
      ],
      "groups": [
        [
          "title": "比べた結果",
          "children": [
            ["t": "bars", "of": "p", "as": "i", "name": "i.name", "value": "i.score"],
            [
              "t": "list", "of": "p", "as": "i",
              "child": ["t": "text", "text": "{i.name}: {i.why}"],
            ],
          ],
        ]
      ],
    ])
    XCTAssertTrue(drop.comes(within: 20))
    shows(called)
  }
  /// Asks, and is answered with a piece. The iPhone goes on to the second step only where it could not show it.
  private func answer(_ block: [String: Any]) {
    let drawn = HomeTests.step(calls: [("show", ["blocks": [block]])])
    server.give("/v1/turns", steps: [{ _ in drawn }, { _ in HomeTests.step("まだありません") }])
    app.wordField.tap()
    app.wordField.typeText("?\n")
  }
  private func begin() {
    app.launch()
    XCTAssertTrue(app.wordField.comes(within: 20))
  }
  /// With what it kept, where the first start had nothing.
  private func reopen() {
    app.terminate()
    app.launchEnvironment["PERULA_FILES"] = nil
    begin()
  }
  private func shows(_ words: String) {
    let it = app.descendants(matching: .any).matching(
      NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", words, words)
    ).firstMatch
    XCTAssertTrue(it.comes(within: 10), words)
  }
  private func tap(_ button: XCUIElement) {
    XCTAssertTrue(button.comes(within: 10))
    _ = button.canBeHit(within: 5)
    for _ in 0..<5 where !button.isHittable { app.swipeUp(velocity: .slow) }
    button.tap()
  }
  /// In the light and in the dark.
  private func shots(_ name: String) {
    for (look, words) in [(XCUIDevice.Appearance.light, "light"), (.dark, "dark")] {
      XCUIDevice.shared.appearance = look
      sleep(1)
      let shot = XCTAttachment(screenshot: app.screenshot())
      (shot.name, shot.lifetime) = ("\(name)-\(words)", .keepAlways)
      add(shot)
    }
    XCUIDevice.shared.appearance = .light
  }
}
