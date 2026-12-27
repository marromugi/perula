import XCTest

/// The screens a person lives in, on what the build before left on the iPhone, with a server that answers what it is told to.
@MainActor final class HomeTests: XCTestCase {
  private let app = XCUIApplication()
  private var server: StubServer!

  override func setUp() async throws {
    continueAfterFailure = false
    server = try StubServer()
    app.launchEnvironment = [
      "PERULA_HOME": "1", "PERULA_SERVER": await server.start(), "PERULA_TOKEN": "made-up",
    ]
    speak("ja")
  }
  override func tearDown() async throws { server.stop() }

  private func speak(_ language: String) {
    app.launchArguments = [
      "-AppleLanguages", "(\(language))", "-AppleLocale", language == "ja" ? "ja_JP" : "en_US",
      "-maySend-words", "<true/>", "-maySend-collected-everywhere", "<true/>",
      "-maySend-receipts", "<true/>", "-maySend-pictures", "<false/>",
    ]
  }
  private func begin(kept: Bool) throws {
    app.launchEnvironment["PERULA_FILES"] =
      kept
      ? try XCTUnwrap(Bundle(for: HomeTests.self).url(forResource: "Files", withExtension: nil))
        .path
      : ""
    app.launch()
    XCTAssertTrue(app.textFields.firstMatch.waitForExistence(timeout: 20))
  }
  private func any(_ words: String) -> XCUIElement {
    app.descendants(matching: .any).matching(
      NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", words, words)
    ).firstMatch
  }
  private func shows(_ words: String, _ time: Double = 10) {
    XCTAssertTrue(any(words).waitForExistence(timeout: time), words)
  }
  private func press(_ words: String) {
    let button = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
    XCTAssertTrue(button.waitForExistence(timeout: 10), words)
    // A menu still opening closes when swiped.
    _ = button.wait(for: \.isHittable, toEqual: true, timeout: 2)
    for _ in 0..<5 where !button.isHittable { app.swipeUp(velocity: .slow) }
    button.tap()
  }
  private func say(_ words: String) {
    let field = app.textFields.firstMatch
    field.tap()
    field.typeText(words + "\n")
  }
  private func shot(_ name: String) {
    let shot = XCTAttachment(screenshot: app.screenshot())
    (shot.name, shot.lifetime) = (name, .keepAlways)
    add(shot)
  }

  func testShowsWhatTheBuildBeforeLeft() throws {
    try begin(kept: true)
    press("ためたものを見る")
    shows("春の結婚式")
    shot("ja-all")
    press("春の結婚式")
    shows("川辺のホール")
    shot("ja-project")
  }

  /// Every sheet the menu opens, with nothing kept, in both languages.
  func testOpensEverySheet() throws {
    for (language, menu, sheets, closing) in [
      (
        "ja", "メニュー",
        [
          ("つながっている人", "まだ、だれともつながっていません"), ("行った所", "行った所"), ("家や会社の場所", "場所"),
          ("話し方", "ていねい"), ("Claude に送るもの", "集めたもの"),
        ], ["もどる", "閉じる"]
      ),
      (
        "en", "Menu",
        [
          ("Connected people", "not connected with anyone"),
          ("Where you've been", "Where you've been"),
          ("Home, work", "Place"), ("Voice", "Polite"),
          ("What goes to Claude", "What you've gathered"),
        ], ["Back", "Close"]
      ),
    ] {
      speak(language)
      try begin(kept: false)
      shot("\(language)-home")
      for (index, (name, inside)) in sheets.enumerated() {
        app.buttons[menu].firstMatch.tap()
        press(name)
        shows(inside)
        shot("\(language)-sheet-\(index)")
        if language == "en" { speaksNoJapanese() }
        app.buttons.matching(NSPredicate(format: "label IN %@", closing)).firstMatch.tap()
        XCTAssertTrue(any(inside).waitForNonExistence(timeout: 5), inside)
      }
      app.terminate()
    }
  }

  private func speaksNoJapanese() {
    let labels = app.descendants(matching: .any).matching(
      NSPredicate(format: "label MATCHES '.*[ぁ-んァ-ヶ一-龠].*'"))
    XCTAssertEqual(labels.count, 0, labels.firstMatch.label)
  }

  func testGathersInEnglish() throws {
    speak("en")
    try begin(kept: false)
    speaksNoJapanese()
    press("See What You've Kept")
    press("Start gathering something")
    shot("en-new-project")
    speaksNoJapanese()
    app.textFields.matching(
      NSPredicate(format: "value CONTAINS 'Wedding' OR placeholderValue CONTAINS 'Wedding'")
    ).firstMatch.tap()
    app.typeText("Our wedding")
    press("Start Gathering")
    shows("Pages you share gather here")
    shot("en-project")
    speaksNoJapanese()
  }

  func testTalksAndDoesWhatAButtonSays() throws {
    server.give(
      "/v1/talks",
      events: [
        #"{"type":"words","words":"電話しておくといいよ。"}"#,
        #"{"type":"piece","view":{"part":"card","id":"a","children":[{"part":"text","text":"会場に電話"}]},"buttons":[{"text":"やることに入れる","deed":{"does":"todo","title":"会場に電話"}}]}"#,
        #"{"type":"end","answer":"電話しておくといいよ。"}"#,
      ])
    try begin(kept: true)
    say("次は何をする？")
    shows("電話しておくといいよ")
    press("やることに入れる")
    shows("やることに入れたよ")
    shot("ja-talk")
  }

  /// What was spent goes to a notebook, and begins no talk.
  func testKeepsWhatWasSpent() throws {
    server.give(
      "/v1/notebook-readings",
      #"{"does":"write","notebook":{"name":"会計","template":"money","fields":[{"name":"店","type":"place"},{"name":"日時","type":"moment"},{"name":"合計","type":"money"}]},"values":[{"field":"店","value":"ランチ","source":"said"},{"field":"日時","value":"2026-12-21T12:31","source":"said"},{"field":"合計","value":"1200 JPY","source":"said"}]}"#
    )
    try begin(kept: true)
    say("ランチ 1,200円")
    shows("¥1,200")
    Thread.sleep(forTimeInterval: 2)
    shot("ja-spent")
    XCTAssertTrue(server.requests.contains("POST /v1/notebook-readings"))
    XCTAssertFalse(server.requests.contains { $0.contains("/v1/talks") })
  }

  /// It is pressed among the words, and what was pressed goes along with what is said next, also after the app was closed.
  func testPressesAScreenInATalk() throws {
    for (language, asked, before, left, button, settled, next) in [
      ("ja", "6000円に収めたい", "外すものを選んでみて。", "残り", "これを買う", "海の図鑑を買う", "ほかには？"),
      (
        "en", "Keep it under 6000", "Try leaving some out.", "Left", "Buy These", "Buy Sea Book",
        "What else?"
      ),
    ] {
      speak(language)
      let sea = language == "ja" ? "海の図鑑" : "Sea Book", tea = language == "ja" ? "お茶の本" : "Tea Book"
      let made: [String: Any] = [
        "state": ["buy": ["per": "books", "start": true]],
        "view": [
          "t": "column",
          "children": [
            [
              "t": "text", "size": "huge",
              "text": "\(left) {num(limit - sum(b in books, b.price, $buy[b.id]), 0)}",
            ],
            [
              "t": "each", "of": "books", "as": "b",
              "child": ["t": "check", "bind": "buy[b.id]", "text": "{b.name}"],
            ],
            ["t": "button", "look": "main", "text": button, "do": ["say": settled]],
          ],
        ],
      ]
      let data: [String: Any] = [
        "limit": 6000,
        "books": [
          ["id": "sea", "name": sea, "price": 3800], ["id": "tea", "name": tea, "price": 2400],
        ],
      ]
      func json(_ it: Any) throws -> String {
        String(decoding: try JSONSerialization.data(withJSONObject: it), as: UTF8.self)
      }
      let step = try json(["type": "tool", "made": json(made), "data": json(data)])
      server.give(
        "/v1/talks",
        events: [
          #"{"type":"words","words":"\#(before)"}"#, #"{"type":"drawing"}"#, step,
          #"{"type":"end","answer":"\#(before)"}"#,
        ])
      try begin(kept: true)
      say(asked)
      shows(before)
      shows("\(left) -200")
      shot("\(language)-tool")
      press(tea)
      shows("\(left) 2,200")
      shot("\(language)-tool-pressed")
      if language == "en" { speaksNoJapanese() }
      server.give(
        "/v1/talks", events: [#"{"type":"words","words":"OK"}"#, #"{"type":"end","answer":"OK"}"#])
      press(button)
      shows(settled)
      shows("OK")
      app.terminate()

      app.launchEnvironment["PERULA_FILES"] = nil
      app.launch()
      XCTAssertTrue(app.textFields.firstMatch.waitForExistence(timeout: 20))
      say(next)
      shows("\(left) 2,200")
      shot("\(language)-tool-again")
      let sent = try server.sent(to: "/v1/talks").suffix(3).map {
        try XCTUnwrap(JSONSerialization.jsonObject(with: $0) as? [String: Any])
      }
      XCTAssertEqual(sent.map { $0["said"] as? String }, [asked, settled, next])
      XCTAssertEqual(sent.map { $0["canPress"] as? Bool }, [true, true, true])
      XCTAssertNil(sent[0]["pressed"])
      for one in sent.dropFirst() {
        let pressed = try XCTUnwrap(one["pressed"] as? String)
        let state =
          try JSONSerialization.jsonObject(with: Data(pressed.utf8)) as? [String: [String: Bool]]
        XCTAssertEqual(state, ["buy": ["sea": true, "tea": false]])
      }
      app.terminate()
    }
  }

  /// A talk is words of one size. What is only to be looked at has nothing to press under it.
  func testAnswersInWordsOfOneSize() throws {
    for (language, asked, words, look, suggest, write) in [
      (
        "ja", "どっちがいいと思う？", "川辺のほうかな。窓が大きくて、昼がきれいそう。", "くらべると、こう。", "こう分けるのは、どう？", "書く"
      ),
      (
        "en", "Which one do you like?", "The river one, I think. Big windows, lovely by day.",
        "Side by side, like this.", "How about sorting them so?", "Write"
      ),
    ] {
      speak(language)
      try begin(kept: true)
      func card(_ state: String, _ inside: String = #"{"part":"text","text":"60"}"#) -> String {
        #"{"part":"card","id":"a","state":"\#(state)","children":[\#(inside)]}"#
      }
      func answer(_ words: String, _ view: String?) {
        let piece = view.map { #"{"type":"piece","view":\#($0),"buttons":[]}"# }
        server.give(
          "/v1/talks",
          events: [#"{"type":"words","words":"\#(words)"}"#] + [piece].compactMap(\.self) + [
            #"{"type":"end","answer":"\#(words)"}"#
          ])
        say(asked)
        shows(String(words.suffix(8)))
        Thread.sleep(forTimeInterval: 1)
      }
      let written = app.buttons[write]
      answer(words, nil)
      shot("\(language)-words")
      // In one piece, with its marks: no sentence of it was set apart.
      XCTAssertTrue(app.staticTexts[words].exists, words)
      answer(look, card("set"))
      shot("\(language)-look")
      XCTAssertTrue(app.staticTexts[look].exists, look)
      XCTAssertFalse(written.exists)
      answer(suggest, card("tentative"))
      shot("\(language)-suggest")
      XCTAssertTrue(app.staticTexts[suggest].exists, suggest)
      XCTAssertTrue(written.exists)
      for choice in [
        #"{"part":"choices","options":["60","80"]}"#,
        #"{"part":"button","text":"60","deed":{"does":"say","words":"60"}}"#,
      ] {
        // As deep as a press can lie.
        let boxes = [("scroll", ""), ("grid", #""columns":2,"#), ("row", ""), ("column", "")]
        answer(
          look,
          card(
            "set",
            boxes.reduce(choice) { inside, box in
              #"{"part":"\#(box.0)",\#(box.1)"children":[\#(inside)]}"#
            }))
        XCTAssertTrue(written.exists, choice)
      }
      shot("\(language)-choices")
      app.terminate()
    }
  }

  /// Claude may name a day and no hour. The day must be there to go on from, in a language no words are read in.
  func testAPlanOfOnlyADayKeepsIt() throws {
    speak("en")
    server.give(
      "/v1/talks",
      events: [
        #"{"type":"words","words":"That day is free."}"#,
        #"{"type":"piece","view":{"part":"card","id":"a","children":[{"part":"text","text":"Visit the hall"}]},"buttons":[{"text":"Choose a time","deed":{"does":"plan","title":"Visit the hall","at":"2027-01-16"}}]}"#,
        #"{"type":"end","answer":"That day is free."}"#,
      ])
    try begin(kept: false)
    say("When can I visit?")
    shows("That day is free")
    press("Choose a time")
    shows("Visit the hall")
    shows("Jan 16")
    shows("9:00")
    shot("en-day")
  }

  /// Nothing of what was said leaves before a yes, nor after a no.
  func testSendsNothingWithoutAYes() throws {
    for (language, ask, no, off) in [
      ("ja", "送っていい？", "送らない", "Claude に送るのを切ってあるよ"),
      ("en", "Is it OK to send", "Don't Send", "Sending to Claude is off"),
    ] {
      speak(language)
      app.launchArguments = Array(app.launchArguments.prefix(4))
      try begin(kept: false)
      say("?!")
      shows(ask)
      shot("\(language)-consent")
      XCTAssertFalse(server.requests.contains { $0.contains("/v1/talks") })
      press(no)
      shows(off)
      XCTAssertFalse(server.requests.contains { $0.contains("/v1/talks") })
      app.terminate()
    }
  }

  /// All that would be sent can be read, also where it doesn't fit at once.
  func testShowsAllThatIsAskedAbout() throws {
    for (language, size, asked, last, no) in [
      ("en", "L", "Is it OK to send", "You can turn this off", "Don't Send"),
      ("ja", "L", "送っていい？", "いつでも切れます", "送らない"),
      ("ja", "AccessibilityXL", "送っていい？", "いつでも切れます", "送らない"),
    ] {
      speak(language)
      app.launchArguments =
        Array(app.launchArguments.prefix(4)) + [
          "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategory\(size)",
        ]
      try begin(kept: false)
      say("?!")
      let button = app.buttons[no].firstMatch
      XCTAssertTrue(button.waitForExistence(timeout: 10) && button.isHittable)
      shot("\(language)-\(size)-consent-top")
      let end = app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", last))
        .firstMatch
      for _ in 0..<8 where !(end.exists && end.frame.maxY <= button.frame.minY) { app.swipeUp() }
      XCTAssertTrue(end.exists && end.frame.maxY <= button.frame.minY)
      // Text that was cut short still gives all its words here, but is lower than they need.
      let ask = app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", asked))
        .firstMatch
      XCTAssertGreaterThan(ask.frame.height, 110)
      shot("\(language)-\(size)-consent-end")
      app.terminate()
    }
  }

  func testNamesWhatEndsAConnection() throws {
    speak("en")
    try begin(kept: true)
    app.buttons["Menu"].firstMatch.tap()
    press("Connected people")
    press("Disconnect")
    shows("Disconnect from ハル?")
    shot("en-disconnect")
    XCTAssertEqual(app.buttons.matching(identifier: "Disconnect").count, 2)
    XCTAssertLessThan(app.buttons.matching(identifier: "Cancel").count, 2)
  }

  /// From the money kept to a record, and on to splitting it, in both languages.
  func testSplitsAReceiptAgain() throws {
    for (language, all, split, how, close, one) in [
      ("ja", "ためたものを見る", "分け方を変える", "誰と、どう分ける", "とじる", "川辺のホール"),
      ("en", "See What You've Kept", "Change the Split", "Who's splitting it", "Close", "川辺のホール"),
    ] {
      speak(language)
      try begin(kept: true)
      press(all)
      press("2,480")
      shows("マルヤマ")
      shot("\(language)-notebook")
      press("マルヤマ")
      shows("ハル")
      shot("\(language)-record")
      press(split)
      shows(how)
      shot("\(language)-split")
      app.terminate()
      try begin(kept: true)
      press(all)
      press("春の結婚式")
      press(one)
      shows("庭がある")
      sleep(1)
      shot("\(language)-item")
      app.terminate()
    }
  }

  func testSaysWhenTheServerCannotBeReached() throws {
    for (language, words) in [("ja", "電波"), ("en", "connection")] {
      speak(language)
      server.mood = .silent
      try begin(kept: true)
      say("?!")
      shows(words)
      shot("\(language)-offline")
      app.terminate()
    }
  }

  /// What an outside agent's page opens: who asks, and what it could be shown.
  func testAsksBeforeAnAgentComesIn() throws {
    server.give(
      "/v1/agents/96d62a2bd915a6afb2465070476e7434",
      #"{"name":"Harbor","host":"harbor.example","isVerified":false,"isLocal":false}"#)
    let link = try XCTUnwrap(
      URL(string: "perula://agent#AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8"))
    for (language, unverified, choose, shared, new, make, show) in [
      (
        "ja", "この名前は確かめられていません", "見せるものを選んでください", "ハルと一緒に使っています", "新しいまとまりを作る",
        "作る", "見せて、つながる"
      ),
      (
        "en", "This name has not been verified", "Choose what to show", "You use this with ハル",
        "Make a new collection", "Make", "Show and Connect"
      ),
    ] {
      speak(language)
      try begin(kept: true)
      app.open(link)
      shows(unverified)
      shows(choose)
      // Used with a person, so it can't be shown to an agent.
      shows(shared)
      press(new)
      app.typeText(language == "ja" ? "京都" : "Kyoto")
      press(make)
      shows(show)
      shot("\(language)-agent")
      XCTAssertFalse(server.requests.contains { $0.hasPrefix("PUT") })
      app.terminate()
    }
  }
}
