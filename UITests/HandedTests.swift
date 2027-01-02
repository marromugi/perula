import XCTest

/// Pictures handed over on the first screen, with a server that reads them as it is told to.
@MainActor final class HandedTests: XCTestCase {
  private let app = XCUIApplication()
  private var server: StubServer!

  override func setUp() async throws {
    continueAfterFailure = false
    server = try StubServer()
    app.launchEnvironment = [
      "PERULA_HOME": "1", "PERULA_SERVER": await server.start(), "PERULA_TOKEN": "made-up",
      "PERULA_PICTURE": try Self.receipt().path,
    ]
  }
  override func tearDown() async throws { server.stop() }

  /// Enough words that the picture itself need not go.
  static func receipt() throws -> URL {
    let lines = [
      "ビストロ ハル", "2026年12月20日 12:31", "ランチ 2,000", "コーヒー 480", "小計 2,480", "合計 2,480円",
      "お預かり 3,000", "お釣り 520", "ありがとうございました",
    ]
    let page = CGRect(x: 0, y: 0, width: 900, height: 1200)
    let way = UIGraphicsImageRendererFormat()
    way.scale = 1
    let data = UIGraphicsImageRenderer(bounds: page, format: way).jpegData(
      withCompressionQuality: 0.9
    ) { context in
      UIColor.white.setFill()
      context.fill(page)
      for (row, line) in lines.enumerated() {
        (line as NSString).draw(
          at: CGPoint(x: 80, y: 80 + row * 115),
          withAttributes: [.font: UIFont.systemFont(ofSize: 52)])
      }
    }
    let file = URL.temporaryDirectory.appending(path: "receipt.jpg")
    try data.write(to: file)
    return file
  }

  private func begin(_ language: String = "ja", asked: Bool = true, on folder: URL? = nil) throws {
    app.launchArguments = [
      "-AppleLanguages", "(\(language))", "-AppleLocale", language == "ja" ? "ja_JP" : "en_US",
    ]
    if asked {
      app.launchArguments += ["-maySend-words", "<true/>", "-maySend-pictures", "<true/>"]
    }
    app.launchEnvironment["PERULA_FILES"] = try (folder ?? oneNotebook()).path
    app.launch()
    XCTAssertTrue(app.wordField.comes(within: 20))
  }
  /// Only the notebooks of the sample files, whose handed pictures are asked about too.
  private func oneNotebook() throws -> URL {
    let files = FileManager.default, folder = URL.temporaryDirectory.appending(path: "\(UUID())")
    let kept = try XCTUnwrap(
      Bundle(for: HandedTests.self).url(
        forResource: "notebooks", withExtension: "json", subdirectory: "Files"))
    try files.createDirectory(at: folder, withIntermediateDirectories: true)
    try files.copyItem(at: kept, to: folder.appending(path: "notebooks.json"))
    return folder
  }
  /// Opens it again on what it left.
  private func reopen() {
    app.launchEnvironment["PERULA_FILES"] = nil
    app.launch()
    XCTAssertTrue(app.wordField.comes(within: 20))
  }
  private func any(_ words: String) -> XCUIElement {
    app.descendants(matching: .any).matching(
      NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", words, words)
    ).firstMatch
  }
  private func shows(_ words: String, _ time: Double = 15) {
    XCTAssertTrue(any(words).comes(within: time), words)
  }
  private func press(_ words: String) {
    let button = app.buttons.matching(NSPredicate(format: "label == %@", words)).firstMatch
    XCTAssertTrue(button.comes(within: 10), words)
    _ = button.canBeHit(within: 3)
    button.tap()
  }
  private func write(_ text: String, in place: String) {
    let field = app.textFields.matching(NSPredicate(format: "placeholderValue == %@", place))
      .firstMatch
    XCTAssertTrue(field.comes(within: 5), place)
    XCTAssertTrue(field.canBeHit(within: 5), place)
    field.tap()
    XCTAssertTrue(field.hasKeyboard(within: 5), place)
    field.typeText(text)
  }
  /// What was handed over is told of in one line, which opens.
  private func openLine() {
    let line = app.buttons["handed line"].firstMatch
    if line.exists, line.canBeHit(within: 5) { line.tap() }
  }
  private func shot(_ name: String) {
    let shot = XCTAttachment(screenshot: app.screenshot())
    (shot.name, shot.lifetime) = (name, .keepAlways)
    add(shot)
  }
  private func hand(_ language: String = "ja") {
    press(language == "ja" ? "写真を渡す" : "Hand Over a Photo")
    let choose = language == "ja" ? "写真を選ぶ" : "Choose a Photo"
    press(choose)
    // A menu that was still opening does not take the first press.
    if !app.buttons[choose].firstMatch.waitForNonExistence(timeout: 2) { press(choose) }
  }
  /// iOS asks once whether it may notify, the first time a picture is handed over on this simulator.
  private func letNotify(within time: Double = 3) {
    let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons.element(
      boundBy: 1)
    if allow.comes(within: time), allow.canBeHit(within: 5) { allow.tap() }
  }
  /// A notebook of money opens at this month.
  private func reads(
    _ does: String, _ amount: String? = "2480 JPY",
    _ day: String = Samples.begun(at: "12:31"), words: String? = nil
  ) {
    let field =
      #"{"name":"店","type":"place"},{"name":"日時","type":"moment"},{"name":"合計","type":"money"}"#
    let said = words.map { #","words":"\#($0)""# } ?? ""
    let money = amount.map { #",{"field":"合計","value":"\#($0)","source":"written"}"# } ?? ""
    server.give(
      "/v1/notebook-readings",
      does == "ask"
        ? #"{"does":"ask","values":[]\#(said)}"#
        : #"{"does":"write","notebook":{"name":"会計","template":"money","fields":[\#(field)]},"values":[{"field":"店","value":"ビストロ ハル","source":"written"},{"field":"日時","value":"\#(day)","source":"written"}\#(money)]}"#
    )
  }
  private func proposes() {
    server.give(
      "/v1/notebook-readings",
      #"{"does":"propose","notebook":{"name":"読書","fields":[{"name":"題","type":"text"},{"name":"著者","type":"text"}]},"values":[{"field":"題","value":"こころ","source":"written"}]}"#
    )
  }
  private var readings: Int {
    server.requests.count { $0 == "POST /v1/notebook-readings" }
  }

  func testAsksOneAtATimeInJapanese() throws { try asksOneAtATime(in: "ja") }
  func testAsksOneAtATimeInEnglish() throws { try asksOneAtATime(in: "en") }
  /// The questions in the order a person would meet them, each answered another way.
  private func asksOneAtATime(in language: String) throws {
    let isJapanese = language == "ja"
    func say(_ ja: String, _ en: String) -> String { isJapanese ? ja : en }
    try begin(language)
    reads("write", "2840 JPY")
    hand(language)
    letNotify()
    shows(say("合計は 2,840", "Is the total"))
    XCTAssertTrue(app.images["spot"].comes(within: 15))
    shot("\(language)-is-amount")
    press(say("合っている", "Yes"))
    shows(say("会計ノートの新しい記録", "New in 会計"))
    shot("\(language)-kept")
    press(say("わかりました", "Got It"))

    reads("write", nil)
    hand(language)
    shows(say("合計は、いくらでしたか？", "How much was the total?"))
    shot("\(language)-amount")
    press(say("金額を打つ", "Enter it"))
    // What is to be pressed moves down when the part of the picture comes in above it.
    XCTAssertTrue(app.images["spot"].comes(within: 15))
    write("900", in: say("金額", "Amount"))
    shot("\(language)-enter")
    press(say("これで残す", "Keep This"))
    shows("¥900")
    press(say("わかりました", "Got It"))

    reads("write", nil)
    hand(language)
    XCTAssertTrue(app.images["spot"].comes(within: 15))
    press(say("残さない", "Don't keep"))
    XCTAssertTrue(any(say("残さない", "Don't keep")).waitForNonExistence(timeout: 15))

    reads("write", "2480 JPY", "2036-12-30T12:31")
    hand(language)
    shows(say("日付は 2036年12月30日", "Is the date December 30, 2036"))
    shows("¥2,480")
    shot("\(language)-is-day")
    press(say("直す", "Fix it"))
    shows(say("いつでしたか？", "When was it?"))
    shot("\(language)-fix-day")
    press(say("もどる", "Back"))
    press(say("残さない", "Don't keep"))

    reads("write", "2840 JPY")
    hand(language)
    XCTAssertTrue(app.images["spot"].comes(within: 15))
    press(say("合っている", "Yes"))
    shows(say("先ほどのものと同じレシート", "same receipt"))
    shot("\(language)-is-same")
    press(say("別のもの。残す", "Different, keep"))
    press(say("わかりました", "Got It"))

    proposes()
    hand(language)
    shows(say("読書ノートを作りますか？", "Make a 読書 notebook?"))
    shows("こころ")
    press(say("項目を変える", "Change fields"))
    XCTAssertTrue(app.staticTexts["著者"].comes(within: 5))
    shot("\(language)-fields")
    press(say("もどる", "Back"))
    hand(language)
    shows(say("ほかに 1 つ", "1 more"))
    shot("\(language)-make")
    press(say("作る", "Make it"))
    shows(say("読書ノートの新しい記録", "New in 読書"))
    press(say("わかりました", "Got It"))
    shows(say("読書ノートに残しますか？", "Add to 読書?"))
    shot("\(language)-add")
    press(say("いらない", "No thanks"))

    reads("ask", words: "これは何の写真？")
    hand(language)
    shows(say("この写真を、どうしますか？", "What should I do with this picture?"))
    shot("\(language)-what")
    guard isJapanese else {
      press("Keep the text")
      XCTAssertTrue(any("What should I do with this picture?").waitForNonExistence(timeout: 5))
      return
    }
    press("書いて答える")
    XCTAssertTrue(app.keyboards.firstMatch.comes(within: 5))
    app.typeText("ノートに")
    reads("write")
    press("送る")
    shows("会計ノートの新しい記録")
  }

  func testDoesWhatTheOtherAnswersSayInJapanese() throws { try giveTheOtherAnswers(in: "ja") }
  func testDoesWhatTheOtherAnswersSayInEnglish() throws { try giveTheOtherAnswers(in: "en") }
  /// The answers that the questions above were not given.
  private func giveTheOtherAnswers(in language: String) throws {
    func say(_ ja: String, _ en: String) -> String { language == "ja" ? ja : en }
    func isKept(in book: String, _ name: String) {
      shows(say("\(book)ノートの新しい記録", "New in \(book)"))
      shot("\(language)-\(name)")
      openLine()
      press(say("わかりました", "Got It"))
    }
    func drop(_ answer: String, _ name: String) {
      press(answer)
      let button = app.buttons.matching(NSPredicate(format: "label == %@", answer)).firstMatch
      XCTAssertTrue(button.waitForNonExistence(timeout: 15), answer)
      XCTAssertFalse(any(say("ノートの新しい記録", "New in ")).exists)
      shot("\(language)-\(name)")
    }
    try begin(language)
    reads("write", "2480 JPY", "2036-12-30T12:31")
    hand(language)
    letNotify()
    press(say("合っている", "Yes"))
    isKept(in: "会計", "day-is-right")

    reads("write", "2480 JPY", "2036-11-30T12:31")
    hand(language)
    press(say("直す", "Fix it"))
    app.datePickers.firstMatch.buttons.firstMatch.tap()
    let day = app.buttons.matching(
      NSPredicate(format: "label CONTAINS %@", say("11月15日", "November 15"))
    ).firstMatch
    XCTAssertTrue(day.comes(within: 5))
    day.tap()
    shot("\(language)-day-chosen")
    // The calendar takes the first press outside of it, and those while it closes.
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8)).tap()
    XCTAssertTrue(day.waitForNonExistence(timeout: 5))
    sleep(1)
    press(say("これで残す", "Keep This"))
    isKept(in: "会計", "day-is-fixed")
    // It is the same as the one before only if that has the day that was chosen.
    reads("write", "2480 JPY", "2036-11-15T12:31")
    hand(language)
    press(say("合っている", "Yes"))
    drop(say("同じ。残さない", "Same, don't keep"), "same")

    reads("ask", words: "これは何の写真？")
    hand(language)
    press(say("ノートに残す", "Put in a notebook"))
    reads("write")
    press("会計")
    isKept(in: "会計", "put-in")
    reads("ask", words: "これは何の写真？")
    hand(language)
    drop(say("いらない", "Nothing"), "nothing")

    proposes()
    hand(language)
    drop(say("いらない", "No thanks"), "not-made")
    hand(language)
    press(say("項目を変える", "Change fields"))
    let author = app.switches.matching(NSPredicate(format: "label CONTAINS '著者'")).firstMatch
    XCTAssertTrue(author.comes(within: 5))
    author.switches.firstMatch.tap()
    // The question beneath has a button of the same name.
    let make = app.buttons.matching(NSPredicate(format: "label == %@", say("作る", "Make it")))
    try XCTUnwrap(make.allElementsBoundByIndex.last { $0.isHittable }).tap()
    isKept(in: "読書", "made-with-fields")
  }

  func testComesBackAtOnceAndTakesThreeInARow() throws {
    try begin()
    reads("write")
    server.delay = 4
    hand()
    shows("読めたら知らせます", 3)
    shot("ja-taken")
    letNotify()
    hand()
    hand()
    // Two of the three are the same receipt as the first.
    shows("会計ノートの新しい記録", 30)
    openLine()
    press("わかりました")
    shows("先ほどのものと同じレシート", 30)
    press("同じ。残さない")
    shows("先ほどのものと同じレシート", 30)
    press("同じ。残さない")
    XCTAssertEqual(readings, 3)
  }

  /// The whole of it without coming back to the app: it asks on the notification, and keeps what is answered there.
  func testAsksOnANotificationAndKeepsTheAnswer() throws {
    try begin()
    reads("write", "2840 JPY")
    // Long enough to be asked and to leave, also on a slow machine.
    server.delay = 20
    hand()
    letNotify(within: 10)
    XCUIDevice.shared.press(.home)
    let board = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    let notice = board.descendants(matching: .any).matching(
      NSPredicate(format: "label CONTAINS '合計は 2,840'")
    ).firstMatch
    XCTAssertTrue(notice.comes(within: 60))
    add(XCTAttachment(screenshot: board.screenshot()))
    notice.press(forDuration: 1.5)
    let yes = board.buttons["合っている"].firstMatch
    XCTAssertTrue(yes.comes(within: 10))
    let shot = XCTAttachment(screenshot: board.screenshot())
    (shot.name, shot.lifetime) = ("ja-notice", .keepAlways)
    add(shot)
    yes.tap()
    // Buttons that were still coming up do not take the first press.
    if !yes.waitForNonExistence(timeout: 3) { yes.tap() }
    XCTAssertTrue(yes.waitForNonExistence(timeout: 10))
    XCTAssertNotEqual(app.state, .runningForeground)
    app.activate()
    press("メニュー")
    press("すべてのポケット")
    // What comes up from below moves until it is there.
    sleep(2)
    any("会計").tap()
    shows("ビストロ ハル")
  }

  func testIsReadLaterWhenTheAppWasClosed() throws {
    try begin()
    reads("write")
    server.mood = .silent
    hand()
    letNotify()
    app.terminate()
    server.mood = .answering
    reopen()
    // One whose connection was lost waits a minute.
    shows("会計ノートの新しい記録", 90)
  }

  func testSendsNothingBeforeAYes() throws {
    try begin(asked: false)
    reads("write")
    hand()
    shows("Claude", 10)
    shot("ja-consent")
    XCTAssertEqual(readings, 0)
    press("送らない")
    shows("送っていないので、まだ読めていません")
    shot("ja-refused")
    hand()
    shows("ほかに 1 つ")
    XCTAssertFalse(any("読めたら知らせます").exists)
    XCTAssertEqual(readings, 0)
    press("手で書く")
    XCTAssertTrue(app.staticTexts["店"].comes(within: 5))
    write("1200", in: "金額")
    shot("ja-by-hand")
    press("これで残す")
    shows("会計ノートの新しい記録")
    shows("¥1,200")
    shot("ja-by-hand-kept")
    XCTAssertEqual(readings, 0)
  }

  func testReadsTheFirstOneOnceItMay() throws {
    try begin(asked: false)
    reads("write")
    hand()
    press("送っていい")
    letNotify()
    shows("会計ノートの新しい記録", 30)
    XCTAssertEqual(readings, 1)
  }

  /// How many pictures lie with the notebooks among the app's files, which lie beside the test's own.
  private func notebookPictures() throws -> Int {
    let files = FileManager.default
    return try files.contentsOfDirectory(
      at: URL(filePath: NSHomeDirectory()).deletingLastPathComponent(),
      includingPropertiesForKeys: nil
    ).reduce(0) {
      let folder = $1.appending(path: "Library/Application Support/notebooks").path
      return $0 + ((try? files.contentsOfDirectory(atPath: folder))?.count ?? 0)
    }
  }
  /// Neither the one that was taken back nor the one that may no longer be sent is kept once its answer comes.
  func testKeepsNothingOfWhatWasStopped() throws {
    try begin()
    reads("write")
    server.delay = 15
    // Whether it may notify is settled with this one, since the way to take one back goes after 8 seconds.
    hand()
    letNotify()
    XCTAssertTrue(any("読めたら知らせます").waitForNonExistence(timeout: 15))
    shows("会計ノートの新しい記録", 30)
    let kept = try notebookPictures()
    openLine()
    press("取り消す")
    sleep(1)
    XCTAssertEqual(try notebookPictures(), kept - 1, "the picture stays behind")
    // The way to the settings is longer than an answer usually takes.
    server.delay = 40
    hand()
    press("取り消す")
    hand()
    shows("読めたら知らせます")
    press("メニュー")
    press("Claude に送るもの")
    let pictures = app.switches.matching(NSPredicate(format: "label CONTAINS '写真'")).firstMatch
    XCTAssertTrue(pictures.comes(within: 5))
    pictures.switches.firstMatch.tap()
    sleep(1)
    XCTAssertEqual(pictures.value as? String, "0")
    app.buttons.matching(NSPredicate(format: "label IN {'もどる', '閉じる'}")).firstMatch.tap()
    openLine()
    shows("送っていないので、まだ読めていません")
    sleep(40)
    XCTAssertFalse(any("会計ノートの新しい記録").exists)
    XCTAssertFalse(any("同じレシート").exists)
    shows("送っていないので、まだ読めていません")
    XCTAssertFalse(any("ほかに 1 つ").exists)
  }

  func testWhatWasKeptIsThereWhenItIsOpenedAgain() throws {
    try begin()
    reads("write")
    hand()
    letNotify()
    shows("会計ノートの新しい記録")
    openLine()
    press("わかりました")
    reads("write", "900 JPY")
    hand()
    press("合っている")
    shows("会計ノートの新しい記録")
    press("取り消す")
    reads("ask", words: "これは何の写真？")
    hand()
    press("文字を写して残す")
    XCTAssertTrue(any("この写真を、どうしますか？").waitForNonExistence(timeout: 5))
    app.terminate()
    reopen()
    press("メニュー")
    press("すべてのポケット")
    // What comes up from below moves until it is there.
    sleep(2)
    app.buttons.matching(NSPredicate(format: "label BEGINSWITH '気になったもの'")).firstMatch.tap()
    // The spaces are not always read as they are printed.
    shows("ビストロ")
    shot("ja-copied")
    app.terminate()
    reopen()
    press("メニュー")
    press("すべてのポケット")
    sleep(2)
    any("会計").tap()
    shows("ビストロ ハル")
    XCTAssertFalse(any("¥900").exists)
    app.buttons.matching(NSPredicate(format: "label CONTAINS 'ビストロ ハル'")).firstMatch.tap()
    shows("合計")
    XCTAssertTrue(app.images.allElementsBoundByIndex.contains { $0.frame.height > 150 })
    shot("ja-entry")
  }

  func testSaysWhatHoldsItBack() throws {
    try begin()
    server.give(
      "/v1/notebook-readings", #"{"code":"dailyLimit"}"#, status: "429 Too Many Requests")
    hand()
    letNotify()
    shows("続きは明日読みます")
    try begin()
    server.give("/v1/notebook-readings", #"{"code":"signedOut"}"#, status: "401 Unauthorized")
    hand()
    shows("サインインすると、続きを読みます")
  }

  /// From a sheet on another screen it goes to the first one, where it says what becomes of the picture.
  func testHandsOverWhatWasKept() throws {
    let files = FileManager.default, folder = URL.temporaryDirectory.appending(path: "\(UUID())")
    let left = try XCTUnwrap(
      Bundle(for: HandedTests.self).url(forResource: "Files", withExtension: nil))
    try files.copyItem(at: left, to: folder)
    try files.removeItem(at: folder.appending(path: "handed.json"))
    try files.createDirectory(
      at: folder.appending(path: "kept"), withIntermediateDirectories: true)
    try files.copyItem(at: Self.receipt(), to: folder.appending(path: "kept/b.jpg"))
    try begin(on: folder)
    reads("write")
    server.delay = 5
    press("メニュー")
    press("すべてのポケット")
    // What comes up from below moves until it is there.
    sleep(2)
    app.buttons.matching(NSPredicate(format: "label BEGINSWITH '気になったもの'")).firstMatch.tap()
    sleep(1)
    shot("ja-loose")
    app.buttons.matching(NSPredicate(format: "label BEGINSWITH '写真' AND label != '写真を渡す'"))
      .firstMatch.tap()
    press("ほか")
    press("この写真をノートに残す")
    press("読んでもらう")
    shows("読めたら知らせます")
    shot("ja-from-kept")
    shows("会計ノートの新しい記録", 30)
    XCTAssertEqual(readings, 1)
  }
}
