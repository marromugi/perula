import XCTest

/// What was found on the web, in each of its forms. `Found.json` is what `shown` in `templates.ts` makes of made-up finds.
@MainActor final class FoundTests: XCTestCase {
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

  func testShowsPlacesAndKeepsOne() throws {
    try show("places", until: "1. みなと食堂")
    // The map comes from the network, which the test does not fail for. Its places are out at sea, where nothing has a name.
    _ = app.descendants(matching: .any)["map"].firstMatch.comes(within: 10)
    sleep(3)
    shots("places")
    let first = fromLeft(0, "ポケットに入れる"), second = fromLeft(1, "ポケットに入れる")
    app.raise(first, "ポケットに入れる")
    first.tap()
    let undo = app.buttons["元に戻す"].firstMatch
    XCTAssertTrue(undo.canBeHit(within: 10))
    XCTAssertLessThan(undo.frame.maxY, app.wordField.frame.minY)
    shots("places-kept")
    XCTAssertFalse(first.isEnabled)
    XCTAssertTrue(second.isEnabled)
    for _ in 0..<3 where !second.isHittable { app.swipeDown(velocity: .slow) }
    tap(second)
    let undos = app.buttons.matching(NSPredicate(format: "label == '元に戻す'"))
    XCTAssertTrue(undos.element(boundBy: 1).comes(within: 10))
    XCTAssertFalse(second.isEnabled)
    shot("places-kept-two")
  }

  func testShowsGoods() throws {
    try show("goods", until: "4,980円")
    shots("goods")
    for card in ["真空の水筒 500ml", "軽い水筒"] { app.staticTexts[card].firstMatch.swipeLeft() }
    shots("goods-last")
  }

  func testShowsEventsAndAsksBeforeAPlan() throws {
    try show("events", until: "港の朝市")
    shots("events")
    let plans = app.buttons.matching(NSPredicate(format: "label == '予定に入れる'"))
    XCTAssertEqual(
      plans.element(boundBy: 0).frame.height, plans.element(boundBy: 1).frame.height, accuracy: 1)
    tap(fromLeft(0, "予定に入れる"))
    XCTAssertTrue(app.buttons["この内容にする"].comes(within: 10))
    shots("events-asked")
  }

  func testComparesTwo() throws {
    try show("compare", until: "高速バス")
    shots("compare")
  }

  func testShowsOneAnswer() throws {
    try show("answer", until: "11:00–20:00")
    shots("answer")
  }

  func testTicksOffSteps() throws {
    try show("steps", until: "乾いたタオル")
    tap(app.buttons["選ぶ"].firstMatch)
    shots("steps")
  }

  /// What is over stays above what is being done.
  func testKeepsWhatIsOverWhileItLooks() throws {
    let said = ["近くの店を探しています", "みなと食堂のページを読んでいます", "営業時間を比べています"]
    let steps = said.map { words in
      { @Sendable (_: Data) in
        HomeTests.step(doing: ("look", words), calls: [("run", ["code": "return 1"])])
      }
    }
    server.give("/v1/turns", steps: steps + [{ _ in HomeTests.step("OK") }])
    begin()
    server.delay = 5
    say("?")
    shows(said[2], 20)
    shots("doing")
    shows("OK")
  }

  private func show(_ kind: String, until words: String) throws {
    let file = try XCTUnwrap(
      Bundle(for: FoundTests.self).url(forResource: "Found", withExtension: "json"))
    let all = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any]
    let input = try XCTUnwrap(all?[kind] as? [String: Any])
    let drawn = HomeTests.step("見つかりました。", calls: [("show", input)])
    server.give("/v1/turns", steps: [{ _ in drawn }, { _ in HomeTests.step("OK") }])
    begin()
    say("?")
    shows(words, 20)
  }
  private func begin() {
    app.launch()
    XCTAssertTrue(app.wordField.comes(within: 20))
  }
  private func say(_ words: String) {
    app.wordField.tap()
    app.wordField.typeText(words + "\n")
  }
  private func shows(_ words: String, _ time: Double = 10) {
    let it = app.descendants(matching: .any).matching(
      NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", words, words)
    ).firstMatch
    XCTAssertTrue(it.comes(within: time), words)
  }
  /// The button of a card, counted from the left. VoiceOver reads the cards in that order too.
  private func fromLeft(_ index: Int, _ words: String) -> XCUIElement {
    let all = app.buttons.matching(NSPredicate(format: "label == %@", words))
    let edges = (0..<all.count).map { all.element(boundBy: $0).frame.minX }
    XCTAssertEqual(edges, edges.sorted())
    return all.element(boundBy: index)
  }
  private func tap(_ button: XCUIElement) {
    XCTAssertTrue(button.comes(within: 10))
    _ = button.canBeHit(within: 5)
    for _ in 0..<5 where !button.isHittable { app.swipeUp(velocity: .slow) }
    button.tap()
  }
  /// In the light and in the dark.
  private func shots(_ name: String) {
    sleep(1)
    shot("\(name)-light")
    XCUIDevice.shared.appearance = .dark
    sleep(1)
    shot("\(name)-dark")
    XCUIDevice.shared.appearance = .light
  }
  private func shot(_ name: String) {
    let shot = XCTAttachment(screenshot: app.screenshot())
    (shot.name, shot.lifetime) = (name, .keepAlways)
    add(shot)
  }
}
