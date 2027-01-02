import XCTest

/// An answer written in Markdown, with everything in it that the app draws.
@MainActor final class StylesTests: XCTestCase {
  private let app = XCUIApplication()
  private var server: StubServer!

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

  func testDrawsStylesWithinALine() {
    answer(
      """
      合計は**4,120円**です。先月の~~5,300円~~より下がりました。
      *海辺の本*という題で、*Slanted* と `brew install` も並びます。

      くわしくは[港の案内](https://example.com/port)にあります。

      ## 支度
      1. **予約**: 電話で
      2. 荷物
        - 傘
        - 本
      - [x] 切符
      - [ ] 宿
      """, until: "支度")
    XCTAssertTrue(app.links["港の案内"].firstMatch.exists)
    lacks(["**", "~~", "`", "##", "[x]"])
    shots("styles-line")
  }

  func testDrawsBlocks() {
    answer(
      """
      > 朝は7時に開きます。
      > 雨の日は休みです。

      ```sh
      brew install something-with-a-very-long-name --with-an-option
      echo "**"
      ```

      | 店 | 昼 | 駅から |
      |:--|--:|--:|
      | **みなと食堂** | 980円 | 5分 |
      | あおば亭 | 1,200円 | 12分 |

      ---
      どちらも予約できます。
      """, until: "どちらも予約できます。")
    lacks(["|", "```", "> "])
    shots("styles-blocks")
  }

  func testFitsWhatIsWide() {
    answer(
      """
      ```sh
      brew install something-with-a-very-long-name --with-an-option
      ```

      | 店 | おすすめ | 昼 | 駅から |
      |:--|:--|--:|:-:|
      | **みなと食堂** | 朝にとれた魚の定食が人気で、昼すぎには売り切れることがあります | 980円 | 5分 |
      | あおば亭 | カレー | 1,200円 | 12分 |

      どちらも予約できます。
      """, until: "どちらも予約できます。")
    // Words that wrap keep clear of the rows around them.
    let long = any("朝にとれた").frame
    XCTAssertGreaterThan(long.minY - any("おすすめ").frame.maxY, 15)
    XCTAssertGreaterThan(any("カレー").frame.minY - long.maxY, 15)
    shots("styles-wide")

    let edge = app.windows.firstMatch.frame.maxX
    for (held, last) in [("brew install", "brew install"), ("みなと食堂", "駅から")] {
      XCTAssertGreaterThan(any(last).frame.maxX, edge, last)
      let from = any(held).coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5))
        .withOffset(CGVector(dx: 250, dy: 0))
      from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: -240, dy: 0)))
      sleep(1)
      XCTAssertLessThan(any(last).frame.maxX, edge, last)
    }
    shots("styles-wide-moved")
  }

  private func answer(_ words: String, until last: String) {
    let step = HomeTests.step(words)
    server.give("/v1/turns", steps: [{ _ in step }])
    app.launch()
    XCTAssertTrue(app.wordField.comes(within: 20))
    app.wordField.tap()
    app.wordField.typeText("?\n")
    XCTAssertTrue(any(last).comes(within: 20), last)
  }
  private func any(_ words: String) -> XCUIElement {
    app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", words))
      .firstMatch
  }
  private func lacks(_ marks: [String]) {
    for mark in marks {
      let seen = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", mark))
      XCTAssertEqual(seen.count, 0, mark)
    }
  }
  /// In the light and in the dark.
  private func shots(_ name: String) {
    for (appearance, suffix) in [(XCUIDevice.Appearance.light, "light"), (.dark, "dark")] {
      XCUIDevice.shared.appearance = appearance
      sleep(1)
      let shot = XCTAttachment(screenshot: app.screenshot())
      (shot.name, shot.lifetime) = ("\(name)-\(suffix)", .keepAlways)
      add(shot)
    }
  }
}
