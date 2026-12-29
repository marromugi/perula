import XCTest

/// Picks and writes a way of talking, with a server that answers what it is told to.
@MainActor final class SpeakingTests: XCTestCase {
  private let app = XCUIApplication()
  private var server: StubServer!
  private struct Words {
    let language, menu, title, usual, polite, brief, own, example, field, attempt, yes, no, records,
      back,
      sample, politely, usually, full, untried, answer, asked, off, unreached, usedUp: String
  }
  private static let ja = Words(
    language: "ja", menu: "メニュー", title: "話し方", usual: "いつもの", polite: "ていねい", brief: "あっさり",
    own: "自分で書く", example: "関西弁で、ちょっと毒舌", field: "どう話してほしいか", attempt: "ためす", yes: "送っていい",
    no: "送らない", records: "ノートの記録", back: "もどる", sample: "見本", politely: "いいですね", usually: "おお、いいね",
    full: "200/200",
    untried: "ここで話します",
    answer: "ええなあ、どこのカレーなん？", asked: "カレー食べてきた！", off: "Claude に送るのを切ってあるよ",
    unreached: "うまく答えられなかった", usedUp: "今日はもういっぱい話したみたい")
  private static let en = Words(
    language: "en", menu: "Menu", title: "Voice", usual: "As usual", polite: "Polite",
    brief: "Brief", own: "Write your own", example: "Like a dry old sea captain",
    field: "How you'd like it to talk", attempt: "Try It", yes: "OK to Send", no: "Don't Send",
    records: "Notebook records",
    back: "Back", sample: "Sample", politely: "How lovely", usually: "Ooh, nice",
    full: "200 of 200",
    untried: "it talks here",
    answer: "Aye, curry. And who paid for it?", asked: "Just had curry!",
    off: "Sending to Claude is off", unreached: "I couldn't answer that well",
    usedUp: "We've talked a lot today")

  override func setUp() async throws {
    continueAfterFailure = false
    server = try StubServer()
    app.launchEnvironment = [
      "PERULA_HOME": "1", "PERULA_SERVER": await server.start(), "PERULA_TOKEN": "made-up",
    ]
  }
  override func tearDown() async throws { server.stop() }

  private func begin(_ words: Words, fresh: Bool = true) {
    app.launchArguments = [
      "-AppleLanguages", "(\(words.language))", "-AppleLocale",
      words.language == "ja" ? "ja_JP" : "en_US",
    ]
    // Left out when it is opened again, so that what was kept is there.
    if fresh {
      app.launchEnvironment["PERULA_FILES"] = ""
    } else {
      app.launchEnvironment["PERULA_FILES"] = nil
    }
    app.launch()
    XCTAssertTrue(app.textFields.firstMatch.waitForExistence(timeout: 20))
  }
  private func open(_ words: Words) {
    let pocket = app.buttons[words.language == "ja" ? "ポケット" : "Pocket"].firstMatch
    if pocket.exists, pocket.isHittable { pocket.tap() }
    let menu = app.buttons[words.menu].firstMatch
    _ = menu.wait(for: \.isHittable, toEqual: true, timeout: 5)
    menu.tap()
    let item = app.buttons[words.title]
    XCTAssertTrue(item.waitForExistence(timeout: 5))
    _ = item.wait(for: \.isHittable, toEqual: true, timeout: 2)
    item.tap()
    XCTAssertTrue(app.buttons[words.usual].waitForExistence(timeout: 5))
  }
  private func write(_ text: String, _ words: Words) {
    // A second tap can land on the keyboard that the first brings up.
    if !app.buttons[words.own].isSelected { app.buttons[words.own].tap() }
    let field = app.descendants(matching: .any).matching(
      NSPredicate(format: "label == %@", words.field)
    ).firstMatch
    XCTAssertTrue(field.waitForExistence(timeout: 5))
    // The keyboard comes up by itself over an empty field, and a tap meanwhile can land on it.
    _ = app.keyboards.firstMatch.waitForExistence(timeout: 3)
    Thread.sleep(forTimeInterval: 1.2)
    field.tap()
    field.typeText(text)
  }
  /// The sample as it is read aloud.
  private func samples(_ text: String, _ words: Words) {
    let sample = app.descendants(matching: .any).matching(
      NSPredicate(format: "label == %@ AND value CONTAINS %@", words.sample, text)
    ).firstMatch
    XCTAssertTrue(sample.waitForExistence(timeout: 15), text)
  }
  private func any(_ text: String) -> XCUIElement {
    app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text))
      .firstMatch
  }
  private func shows(_ text: String) {
    XCTAssertTrue(any(text).waitForExistence(timeout: 15), text)
  }
  private func holds(_ text: String) {
    let field = app.descendants(matching: .any).matching(NSPredicate(format: "value == %@", text))
    XCTAssertTrue(field.firstMatch.exists, text)
  }
  private func say(_ text: String) {
    let field = app.textFields.firstMatch
    field.tap()
    field.typeText(text + "\n")
  }
  private func shot(_ name: String) {
    Thread.sleep(forTimeInterval: 0.6)
    let shot = XCTAttachment(screenshot: app.screenshot())
    (shot.name, shot.lifetime) = (name, .keepAlways)
    add(shot)
  }
  private func voices() throws -> [[String: String]] {
    // It is tried in one place, and talked with in another.
    try (server.sent(to: "/v1/talks") + server.sent(to: "/v1/turns")).map {
      let sent = try XCTUnwrap(JSONSerialization.jsonObject(with: $0) as? [String: Any])
      return try XCTUnwrap(sent["voice"] as? [String: String])
    }
  }
  private func answers(_ text: String) {
    server.give(
      "/v1/talks",
      events: [
        #"{"type":"words","words":"\#(text)"}"#, #"{"type":"end","answer":"\#(text)"}"#,
      ])
    server.give(
      "/v1/turns",
      events: [#"{"type":"words","words":"\#(text)"}"#, #"{"type":"end","made":"[]"}"#])
  }

  func testPicksAndWritesInJapanese() throws { try pickAndWrite(Self.ja) }
  func testPicksAndWritesInEnglish() throws { try pickAndWrite(Self.en) }

  private func pickAndWrite(_ words: Words) throws {
    answers(words.answer)
    begin(words)
    open(words)
    XCTAssertTrue(app.buttons[words.polite].isSelected)
    samples(words.politely, words)
    shot("\(words.language)-1-polite")
    app.buttons[words.usual].tap()
    samples(words.usually, words)
    shot("\(words.language)-2-usual")
    write(words.example, words)
    samples(words.untried, words)
    shot("\(words.language)-3-writing")
    // The four of ours were shown without asking the server.
    XCTAssertTrue(server.sent(to: "/v1/talks").isEmpty)
    app.buttons[words.attempt].tap()
    let yes = app.buttons[words.yes]
    XCTAssertTrue(yes.waitForExistence(timeout: 5))
    shot("\(words.language)-4-asked")
    XCTAssertTrue(server.sent(to: "/v1/talks").isEmpty)
    yes.tap()
    samples(words.answer, words)
    shot("\(words.language)-5-tried")
    app.buttons[words.back].tap()
    say(words.asked)
    // What the talk needs is asked first. A no to what it can do without leaves the talk.
    XCTAssertTrue(yes.waitForExistence(timeout: 5))
    XCTAssertFalse(any(words.records).exists)
    shot("\(words.language)-6-needed")
    yes.tap()
    shows(words.records)
    shot("\(words.language)-6-more")
    XCTAssertTrue(server.sent(to: "/v1/turns").isEmpty)
    app.buttons[words.no].tap()
    shows(words.answer)
    shot("\(words.language)-6-talk")
    app.terminate()

    begin(words, fresh: false)
    open(words)
    XCTAssertTrue(app.buttons[words.own].isSelected)
    samples(words.answer, words)
    app.buttons[words.brief].tap()
    app.buttons[words.back].tap()
    answers("OK")
    say(words.asked)
    shows("OK")
    let own = ["from": "person", "words": words.example]
    XCTAssertEqual(try voices(), [own, own, ["from": "ours", "name": "brief"]])
  }

  func testSaysWhyItCannotTryInJapanese() { failToTry(Self.ja) }
  func testSaysWhyItCannotTryInEnglish() { failToTry(Self.en) }

  /// What was written stays, whatever went wrong.
  private func failToTry(_ words: Words) {
    server.mood = .silent
    begin(words)
    open(words)
    app.buttons[words.own].tap()
    XCTAssertFalse(app.buttons[words.attempt].isEnabled)
    write(words.example, words)
    app.buttons[words.attempt].tap()
    XCTAssertTrue(app.buttons[words.yes].waitForExistence(timeout: 5))
    app.buttons[words.yes].tap()
    shows(words.unreached)
    shot("\(words.language)-7-unreached")
    server.mood = .answering
    server.give("/v1/talks", #"{"code":"dailyLimit"}"#, status: "429 Too Many Requests")
    app.buttons[words.attempt].tap()
    shows(words.usedUp)
    shot("\(words.language)-8-used-up")
    server.give("/v1/talks", events: [#"{"type":"drawing"}"#, #"{"type":"end","answer":"x"}"#])
    app.buttons[words.attempt].tap()
    shows(words.unreached)
    holds(words.example)
    // It goes with the words it was about. More can be typed than is sent, until the writing ends.
    write(String(repeating: "a", count: 210), words)
    XCTAssertTrue(app.staticTexts[words.unreached].waitForNonExistence(timeout: 2))
    let field = app.descendants(matching: .any).matching(
      NSPredicate(format: "label == %@", words.field)
    ).firstMatch
    XCTAssertEqual((field.value as? String)?.utf16.count, words.example.utf16.count + 210)
    XCTAssertTrue(app.buttons[words.attempt].isHittable)
    shot("\(words.language)-10-over")
    app.buttons[words.attempt].tap()
    shows(words.unreached)
    XCTAssertTrue(app.staticTexts[words.full].exists)
    let kept = expectation(
      for: NSPredicate { field, _ in
        ((field as? XCUIElement)?.value as? String)?.utf16.count == 200
      }, evaluatedWith: field)
    wait(for: [kept], timeout: 3)
    shot("\(words.language)-11-full")
    // An answer takes the place of what went wrong, and is only of the words it was asked with.
    answers(words.answer)
    app.buttons[words.attempt].tap()
    samples(words.answer, words)
    XCTAssertFalse(app.staticTexts[words.unreached].exists)
    field.tap()
    // Wherever the tap put the cursor, this changes the words.
    field.typeText(XCUIKeyboardKey.delete.rawValue + "b")
    samples(words.untried, words)
  }

  /// What is picked meanwhile shows at once, and the answer to what was tried does not come after it.
  func testPicksAnotherWhileTrying() {
    let words = Self.ja
    server.give(
      "/v1/talks", events: [#"{"type":"words","words":"おそい"}"#, #"{"type":"end","answer":"おそい"}"#])
    server.delay = 4
    begin(words)
    open(words)
    write(words.example, words)
    app.buttons[words.attempt].tap()
    app.buttons[words.yes].tap()
    samples("考えているよ", words)
    app.buttons[words.usual].tap()
    let sample = app.descendants(matching: .any).matching(
      NSPredicate(format: "label == %@ AND value CONTAINS %@", words.sample, words.usually)
    ).firstMatch
    XCTAssertTrue(sample.waitForExistence(timeout: 2))
    Thread.sleep(forTimeInterval: 4)
    app.buttons[words.own].tap()
    samples(words.untried, words)
  }

  /// The keyboard may correct the last word as it goes; what it leaves is what is tried.
  func testTriesWhatTheKeyboardCorrects() throws {
    let words = Self.en
    answers(words.answer)
    begin(words)
    open(words)
    write(words.example, words)
    app.buttons[words.attempt].tap()
    app.buttons[words.yes].tap()
    samples(words.answer, words)
    let field = app.descendants(matching: .any).matching(
      NSPredicate(format: "label == %@", words.field)
    ).firstMatch
    // After the last letter, where a word can be corrected.
    field.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.25)).tap()
    field.typeText(" teh")
    XCTAssertEqual(field.value as? String, words.example + " teh")
    app.buttons[words.attempt].tap()
    samples(words.answer, words)
    XCTAssertEqual(try voices().last?["words"], field.value as? String)
    XCTAssertEqual(try voices().count, 2)
  }

  func testSendsNothingWithoutAYes() {
    for words in [Self.ja, Self.en] {
      begin(words)
      open(words)
      write(words.example, words)
      app.buttons[words.attempt].tap()
      XCTAssertTrue(app.buttons[words.no].waitForExistence(timeout: 5))
      app.buttons[words.no].tap()
      shows(words.off)
      shot("\(words.language)-9-off")
      XCTAssertTrue(server.sent(to: "/v1/talks").isEmpty)
      app.terminate()
    }
  }
}
