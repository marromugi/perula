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
      "-maySend-words", "<true/>", "-maySend-collected-looked-up", "<true/>",
      "-maySend-records", "<true/>", "-maySend-todos", "<true/>",
      "-maySend-plans-in-talk", "<false/>",
      "-maySend-receipts", "<true/>", "-maySend-pictures", "<false/>",
    ]
  }
  private func begin(kept: Bool) throws {
    app.launchEnvironment["PERULA_FILES"] =
      kept ? try Samples.copy(to: .temporaryDirectory.appending(path: "\(UUID())")).path : ""
    app.launch()
    XCTAssertTrue(app.wordField.comes(within: 20))
  }
  private func any(_ words: String) -> XCUIElement {
    app.descendants(matching: .any).matching(
      NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", words, words)
    ).firstMatch
  }
  private func shows(_ words: String, _ time: Double = 10) {
    XCTAssertTrue(any(words).comes(within: time), words)
  }
  private func press(_ words: String) {
    let button = app.buttons.matching(
      NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", words, words)
    ).firstMatch
    XCTAssertTrue(button.comes(within: 10), words)
    // A menu still opening closes when swiped.
    _ = button.canBeHit(within: 5)
    for _ in 0..<5 where !button.isHittable { app.swipeUp(velocity: .slow) }
    button.tap()
  }
  /// Something in the open pocket.
  private func pressInside(_ words: String) {
    // A laid value has the name of its card in it, and is changed when pressed.
    let button = app.scrollViews.buttons.matching(
      NSPredicate(format: "label CONTAINS %@ AND identifier != 'value'", words)
    ).firstMatch
    app.raise(button, words)
    button.tap()
  }
  /// A row of an open menu. While it opens, its rows are there and yet can't be hit.
  private func choose(_ words: String) {
    let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
    XCTAssertTrue(row.comes(within: 10), words)
    _ = row.canBeHit(within: 5)
    row.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.5)).tap()
  }
  /// All the pockets, which are only in the menu.
  private func list(_ language: String = "ja") {
    press(language == "ja" ? "メニュー" : "Menu")
    choose(language == "ja" ? "すべてのポケット" : "All Pockets")
  }
  private func say(_ words: String) {
    let field = app.wordField
    field.tap()
    field.typeText(words + "\n")
  }
  /// The sheet goes once the memo is kept.
  private func keepMemo() {
    let keep = app.buttons["keepMemo"].firstMatch
    XCTAssertTrue(keep.canBeHit(within: 10))
    keep.tap()
    XCTAssertTrue(app.textViews["memo"].waitForNonExistence(timeout: 10))
  }
  /// A picture behind a pocket takes a moment to be drawn, and what comes in to come to rest.
  private func shotAtRest(_ name: String) {
    sleep(3)
    shot(name)
  }
  private func shot(_ name: String) {
    let shot = XCTAttachment(screenshot: app.screenshot())
    (shot.name, shot.lifetime) = (name, .keepAlways)
    add(shot)
  }

  func testShowsWhatTheBuildBeforeLeft() throws {
    try begin(kept: true)
    list()
    shows("春の結婚式")
    shot("ja-all")
    press("春の結婚式")
    shows("川辺のホール")
    shotAtRest("ja-project")
  }

  /// A pocket keeps the colour and the sign it is given.
  func testGivesAPocketAColorAndASign() throws {
    try begin(kept: true)
    list()
    shows("春の結婚式")
    shot("ja-pockets")
    press("春の結婚式")
    shows("川辺のホール")
    shotAtRest("ja-pocket")
    press("このポケットのメニュー")
    choose("色とアイコンを変える")
    press("そら")
    press("音楽")
    XCTAssertTrue(app.buttons["音楽"].firstMatch.isSelected)
    shot("ja-pocket-look")
    press("これでよい")
    shot("ja-pocket-blue")
    press("このポケットのメニュー")
    choose("色とアイコンを変える")
    XCTAssertTrue(app.buttons["音楽"].firstMatch.comes(within: 10))
    XCTAssertTrue(app.buttons["音楽"].firstMatch.isSelected)
    XCTAssertTrue(app.buttons["そら"].firstMatch.isSelected)
  }

  /// What lies in a pocket takes the form that is picked, as far as there is something for it.
  func testShowsAPocketInAnotherForm() throws {
    try begin(kept: true)
    list()
    press("春の結婚式")
    shows("川辺のホール")
    for (form, name) in [
      ("行", "row"), ("数字", "figure"), ("地図", "map"), ("文章", "text"), ("それぞれの形", "own"),
    ] {
      press("このポケットのメニュー")
      choose("中の並びを変える")
      press("写真の見せ方")
      // A part that can be added has the name of a form, and lies behind the menu.
      let row = app.collectionViews.buttons[form].firstMatch
      XCTAssertTrue(row.canBeHit(within: 10), form)
      row.tap()
      let done = app.buttons["これでよい"].firstMatch
      app.raise(done, "これでよい")
      done.tap()
      XCTAssertTrue(done.waitForNonExistence(timeout: 10))
      shows("川辺のホール")
      shotAtRest("ja-pocket-as-\(name)")
    }
    pressInside("川辺のホール")
  }

  /// The name and the day of a pocket are changed where they stand, and the picture melts away on the way up.
  func testChangesAPocketWhereItStands() throws {
    try begin(kept: true)
    list()
    press("春の結婚式")
    shows("川辺のホール")
    app.buttons["name"].firstMatch.tap()
    let name = app.textFields["name"].firstMatch
    XCTAssertTrue(name.comes(within: 5))
    XCTAssertTrue(name.hasKeyboard(within: 5))
    name.typeText("と旅")
    shotAtRest("ja-pocket-name")
    press("完了")
    shows("春の結婚式と旅")
    app.buttons["day"].firstMatch.tap()
    shows("日にちをなくす")
    shotAtRest("ja-pocket-day")
    // What was said of the new name has made way for it.
    XCTAssertTrue(app.buttons["取り消す"].waitForNonExistence(timeout: 2))
    press("日にちをなくす")
    XCTAssertTrue(app.buttons["day"].waitForNonExistence(timeout: 5))
    shotAtRest("ja-pocket-no-day")
    press("このポケットのメニュー")
    choose("日にちを決める")
    XCTAssertTrue(app.buttons["day"].firstMatch.comes(within: 5))
    press("完了")
    app.swipeUp(velocity: .slow)
    shotAtRest("ja-pocket-up")
    app.swipeUp()
    shotAtRest("ja-pocket-far-up")
  }

  /// Every sheet the menu opens, with nothing kept, in both languages.
  func testOpensEverySheet() throws {
    // The names of the calendars are in the language of whoever made them.
    app.resetAuthorizationStatus(for: .calendar)
    for (language, menu, sheets, closing) in [
      (
        "ja", "メニュー",
        [
          ("つながっている人", "まだ、だれともつながっていません"), ("行った所", "行った所"), ("家や会社の場所", "場所"),
          ("話し方", "ていねい"), ("カレンダー", "カレンダー"), ("Claude に送るもの", "集めたもの"),
        ], ["もどる", "閉じる"]
      ),
      (
        "en", "Menu",
        [
          ("Connected people", "not connected with anyone"),
          ("Where you've been", "Where you've been"),
          ("Home, work", "Place"), ("Voice", "Polite"), ("Calendars", "Calendars"),
          ("What goes to Claude", "What you've gathered"),
        ], ["Back", "Close"]
      ),
    ] {
      speak(language)
      try begin(kept: false)
      shot("\(language)-home")
      for (index, (name, inside)) in sheets.enumerated() {
        press(menu)
        choose(name)
        shows(inside)
        shot("\(language)-sheet-\(index)")
        if language == "en" { speaksNoJapanese() }
        app.buttons.matching(NSPredicate(format: "label IN %@", closing)).firstMatch.tap()
        XCTAssertTrue(any(inside).waitForNonExistence(timeout: 5), inside)
      }
      app.terminate()
    }
  }

  /// What is said is kept on the server only from when the person turns it on until they turn it off.
  func testKeepsATalkForDebuggingOnlyWhileItIsOn() throws {
    for (language, leaving, menu, sheet, name, closing) in [
      ("ja", "会話を閉じる", "メニュー", "Claude に送るもの", "デバッグ用に残す", ["もどる", "閉じる"]),
      (
        "en", "Close the Conversation", "Menu", "What goes to Claude", "Keep for Debugging",
        ["Back", "Close"]
      ),
    ] {
      speak(language)
      // A run that stopped halfway leaves it on.
      app.launchArguments += ["-keepsForDebugging", "<false/>"]
      server.give(
        "/v1/turns",
        steps: [{ _ in Self.step("OK1") }, { _ in Self.step("OK2") }, { _ in Self.step("OK3") }])
      try begin(kept: false)
      func turn(to value: String) {
        press(leaving)
        press(menu)
        choose(sheet)
        let keep = app.switches.matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch
        app.raise(keep, name)
        XCTAssertEqual(keep.value as? String, value == "1" ? "0" : "1")
        shot("\(language)-keep-before-\(value)")
        keep.switches.firstMatch.tap()
        sleep(1)
        XCTAssertEqual(keep.value as? String, value)
        shot("\(language)-keep-\(value)")
        app.buttons.matching(NSPredicate(format: "label IN %@", closing)).firstMatch.tap()
        XCTAssertTrue(keep.waitForNonExistence(timeout: 5))
      }
      func mayKeep() throws -> Bool {
        let sent = try JSONSerialization.jsonObject(
          with: try XCTUnwrap(server.sent(to: "/v1/turns").last))
        return (sent as? [String: Any])?["mayKeep"] as? Bool ?? false
      }
      say("?")
      shows("OK1")
      XCTAssertFalse(try mayKeep())
      turn(to: "1")
      say("?")
      shows("OK2")
      XCTAssertTrue(try mayKeep())
      turn(to: "0")
      say("?")
      shows("OK3")
      XCTAssertFalse(try mayKeep())
      app.terminate()
    }
  }

  /// The agent is named where how it talks is chosen, and takes the name it is given.
  func testNamesTheAgent() throws {
    try begin(kept: true)
    press("メニュー")
    choose("話し方")
    XCTAssertTrue(app.buttons["perulaの名前を変える"].comes(within: 10))
    shotAtRest("ja-voice-name")
    press("perulaの名前を変える")
    shows("名前を付けてください")
    app.textFields["名前"].firstMatch.typeText("つゆ")
    shows("「つゆ」と呼べます")
    shot("ja-name")
    press("この名前にする")
    XCTAssertTrue(app.buttons["つゆの名前を変える"].comes(within: 10))
  }

  /// The pockets open from the first screen, are found by what is in them, and what is opened from them leads back to them.
  func testOpensThePockets() throws {
    try begin(kept: true)
    XCTAssertTrue(app.buttons["ポケット"].comes(within: 10))
    app.buttons["ポケット"].firstMatch.tap()
    shows("ポケットを作る")
    shotAtRest("ja-pockets")
    let search = app.textFields["ポケットと中のものを探す"].firstMatch
    search.tap()
    search.typeText("川辺のホール")
    XCTAssertTrue(app.buttons["会計"].waitForNonExistence(timeout: 5))
    shows("春の結婚式")
    shotAtRest("ja-pockets-found")
    press("探す言葉を消す")
    pressInside("春の結婚式")
    XCTAssertTrue(app.buttons["pocketMore"].comes(within: 10))
    press("もどる")
    XCTAssertTrue(app.buttons["pocketMore"].waitForNonExistence(timeout: 5))
    pressInside("春の結婚式")
    XCTAssertTrue(app.buttons["pocketMore"].comes(within: 10))
  }

  /// The pockets come up under the finger, and what is opened from them leads back to them.
  func testPullsThePocketsUp() throws {
    try begin(kept: true)
    XCTAssertTrue(app.buttons["ポケット"].comes(within: 10))
    app.swipeUp()
    shows("ポケットを作る")
    shotAtRest("ja-pulled-up")
    pressInside("春の結婚式")
    XCTAssertTrue(app.buttons["pocketMore"].comes(within: 10))
    press("もどる")
    XCTAssertTrue(app.buttons["pocketMore"].waitForNonExistence(timeout: 5))
    pressInside("春の結婚式")
    XCTAssertTrue(app.buttons["pocketMore"].comes(within: 10))
  }

  /// However much waits, the first screen has one line and a field. The rest is told of when it is asked for.
  func testStartsWithAlmostNothing() throws {
    try begin(kept: true)
    XCTAssertTrue(app.buttons["ポケット"].comes(within: 10))
    shot("ja-top")
    XCTAssertFalse(app.buttons["わかりました"].exists)
    XCTAssertFalse(app.buttons["春の結婚式"].exists)
    XCTAssertLessThanOrEqual(
      app.buttons.allElementsBoundByIndex.filter { $0.isHittable && $0.isEnabled }.count, 6)
    press("メニュー")
    choose("お知らせ")
    shot("ja-notices")
    press("閉じる")
    XCTAssertTrue(app.buttons["ポケット"].comes(within: 10))
  }

  /// A page that an older version wrote is not told of any more, and nothing is sent to write another.
  func testTellsOfNoDiary() throws {
    let folder = URL.temporaryDirectory.appending(path: "diary-\(UUID())")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let page: [String: Any] = [
      "day": "2026-12-28", "title": "お昼は、あおば食堂でした", "isRead": false, "rest": [Any](),
      "parts": [["words": "昼過ぎに、レシートを渡してくれました。", "of": [Any]()]],
    ]
    try Data(Self.json(["pages": [page]]).utf8).write(to: folder.appending(path: "days.json"))
    let project: [String: Any] = [
      "id": UUID().uuidString, "name": "春の旅行", "at": 788_000_000, "isPutAway": false,
    ]
    try Data(Self.json(["projects": [project], "deeds": []]).utf8).write(
      to: folder.appending(path: "projects.json"))
    app.launchEnvironment["PERULA_FILES"] = folder.path
    app.launch()
    XCTAssertTrue(app.buttons["ポケット"].comes(within: 10))
    shot("ja-face")
    XCTAssertFalse(any("日記").exists)
    XCTAssertFalse(server.requests.contains { $0.contains("/v1/days") })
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
    list("en")
    press("Start gathering something")
    shotAtRest("en-new-project")
    speaksNoJapanese()
    app.textFields.matching(
      NSPredicate(format: "value CONTAINS 'Wedding' OR placeholderValue CONTAINS 'Wedding'")
    ).firstMatch.tap()
    app.typeText("Our wedding")
    press("Start Gathering")
    shows("Nothing in here yet")
    shotAtRest("en-project")
    speaksNoJapanese()
  }

  /// One step of an answer, as the server tells it.
  nonisolated static func step(
    _ words: String? = nil, doing: (kind: String, words: String)? = nil,
    calls: [(name: String, input: [String: Any])] = []
  ) -> [String] {
    var events: [[String: Any]] = words.map { [["type": "words", "words": $0]] } ?? []
    if let doing { events.append(["type": "doing", "kind": doing.kind, "words": doing.words]) }
    for (index, call) in calls.enumerated() {
      events.append([
        "type": "call", "id": "call\(index)", "name": call.name, "input": json(call.input),
      ])
    }
    return (events + [["type": "end", "made": "[]"]]).map(json)
  }
  nonisolated static func json(_ it: Any) -> String {
    (try? JSONSerialization.data(withJSONObject: it)).map { String(decoding: $0, as: UTF8.self) }
      ?? ""
  }
  /// What the script of the step before gave back.
  private nonisolated static func output(_ body: Data) -> String {
    let sent = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any]
    let steps = sent?["steps"] as? [[String: Any]], results = steps?.last?["results"]
    return (results as? [[String: Any]])?.first?["output"] as? String ?? ""
  }

  /// Looks a thing up here, shows it, and what is shown can be opened, ticked and chosen from.
  func testDrawsAScreenThatFollowsWhatIsPressed() throws {
    speak("ja")
    let screen: [String: Any] = [
      "type": "screen", "tables": ["r": ["find": ["kind": "もの"]]], "state": ["n": ["start": 2]],
      "groups": [
        [
          "children": [
            ["t": "number", "label": "合わせて", "value": "{$n * 100}", "unit": "円", "huge": true]
          ]
        ],
        [
          "title": "集めたもの", "card": true,
          "children": [
            [
              "t": "list", "of": "r", "as": "i",
              "child": [
                "t": "row",
                "children": [
                  ["t": "photo", "of": "i.id", "shape": "tiny"],
                  ["t": "text", "text": "{i.name}", "fill": true],
                ],
              ],
            ],
            [
              "t": "row",
              "children": [
                ["t": "text", "text": "人数", "fill": true],
                ["t": "stepper", "bind": "n", "min": 0, "max": 9, "unit": "人"],
              ],
            ],
            ["t": "button", "text": "これにする", "look": "main", "do": ["say": "{$n}人で決まり"]],
          ],
        ],
      ],
    ]
    let drawn = Self.step(calls: [("show", ["blocks": [screen]])])
    server.give(
      "/v1/turns",
      steps: [
        { _ in drawn },
        { _ in Self.step("わかった") },
        { _ in Self.step("わかった") },
      ])
    try begin(kept: true)
    say("まとめて")
    shows("集めたもの")
    shows("川辺のホール")
    shot("ja-screen")
    let more = app.buttons["増やす"].firstMatch
    for _ in 0..<5 where !more.isHittable { app.swipeUp(velocity: .slow) }
    more.tap()
    let settle = app.buttons["これにする"].firstMatch
    for _ in 0..<5 where !settle.isHittable { app.swipeUp(velocity: .slow) }
    shot("ja-screen-pressed")
    // Laid in a pocket, it is there with what was set in it.
    let lay = app.buttons["ポケットに置く"].firstMatch
    for _ in 0..<5 where !lay.isHittable { app.swipeUp(velocity: .slow) }
    lay.tap()
    app.buttons["春の結婚式"].firstMatch.tap()
    shows("「春の結婚式」に置いてあります")
    app.buttons["会話を閉じる"].firstMatch.tap()
    list()
    press("春の結婚式")
    shows("合わせて")
    shows("3人")
    shot("ja-pocket-screen")
    pressInside("これにする")
    shows("3人で決まり")
    app.buttons["会話を閉じる"].firstMatch.tap()
    pressInside("この画面を変える")
    choose("外す")
    XCTAssertTrue(any("合わせて").waitForNonExistence(timeout: 10))
  }

  /// The pockets come in an answer by their names, and what is opened from there leads back to it.
  func testShowsThePocketsWhenAsked() throws {
    for (language, asked, back) in [("ja", "何が入ってる？", "もどる"), ("en", "What's in there?", "Back")] {
      speak(language)
      server.give(
        "/v1/turns",
        steps: [
          { _ in
            Self.step(calls: [
              (
                "show",
                ["blocks": [["type": "words", "text": "OK"], ["type": "pockets"]]]
              )
            ])
          }
        ])
      try begin(kept: true)
      XCTAssertFalse(app.buttons["春の結婚式"].exists)
      say(asked)
      let pocket = app.buttons["春の結婚式"].firstMatch
      XCTAssertTrue(pocket.comes(within: 20))
      shot("\(language)-asked-pockets")
      pocket.tap()
      shows("川辺のホール")
      // The pocket is still on its way up, and its name comes to where the button was.
      let way = app.buttons.matching(NSPredicate(format: "label == %@", back)).firstMatch
      XCTAssertTrue(way.canBeHit(within: 10))
      way.tap()
      XCTAssertTrue(app.buttons["春の結婚式"].firstMatch.comes(within: 10))
      XCTAssertTrue(any(asked).exists)
      app.terminate()
    }
  }

  func testLooksThingsUpAndShowsThemInJapanese() throws {
    try looksThingsUp(
      in: "ja", asked: "式場はどこ？", look: "ここだよ。", bring: "靴", map: "地図", option: "もっと見る",
      answer: "これで全部だよ")
  }
  func testLooksThingsUpAndShowsThemInEnglish() throws {
    try looksThingsUp(
      in: "en", asked: "Which hall was it?", look: "Here it is.", bring: "Shoes", map: "Map",
      option: "Show more", answer: "That's all")
  }
  private func looksThingsUp(
    in language: String, asked: String, look: String, bring: String, map: String, option: String,
    answer: String
  ) throws {
    speak(language)
    server.give(
      "/v1/turns",
      steps: [
        { _ in
          Self.step(calls: [
            ("run", ["code": "return perula.find({text: '川辺', kind: 'もの'})[0].id"])
          ])
        },
        { body in
          let id = Self.output(body).trimmingCharacters(in: ["\""])
          return Self.step(calls: [
            (
              "show",
              [
                "blocks": [
                  ["type": "words", "text": look],
                  ["type": "cards", "ids": [id], "fields": ["費用", "ひとこと"]],
                  [
                    "type": "times",
                    "items": [
                      ["at": "9:30", "label": bring, "note": map],
                      ["at": "13:00", "label": option],
                    ],
                  ],
                  [
                    "type": "bars",
                    "items": [["label": bring, "value": 12], ["label": map, "value": 3]],
                  ],
                  ["type": "check", "items": [bring, map]],
                  ["type": "choice", "options": [option, map]],
                ]
              ]
            )
          ])
        },
        { _ in Self.step(answer) },
      ])
    try begin(kept: true)
    say(asked)
    shows(look)
    shows("川辺のホール")
    shot("\(language)-shown")
    let sent = try server.sent(to: "/v1/turns").suffix(2).map {
      try XCTUnwrap(JSONSerialization.jsonObject(with: $0) as? [String: Any])
    }
    XCTAssertTrue((sent[0]["overview"] as? String ?? "").contains("春の結婚式"))
    XCTAssertNotNil(
      Self.output(try XCTUnwrap(server.sent(to: "/v1/turns").last)).firstMatch(of: /^"c[0-9]+"$/))
    let tick = app.buttons[bring].firstMatch
    for _ in 0..<5 where !tick.isHittable { app.swipeUp(velocity: .slow) }
    tick.tap()
    XCTAssertTrue(tick.isSelected)
    shot("\(language)-shown-below")
    app.buttons.matching(identifier: "option").firstMatch.tap()
    shows(answer)
    let next = try XCTUnwrap(
      JSONSerialization.jsonObject(with: try XCTUnwrap(server.sent(to: "/v1/turns").last))
        as? [String: Any])
    XCTAssertEqual(next["said"] as? String, option)
    let before = (next["earlier"] as? [[String: Any]])?.last?["answer"] as? String ?? ""
    XCTAssertTrue(before.contains("川辺のホール") && before.contains("\(bring)(済み)"), before)
    let card = app.buttons.matching(identifier: "card").firstMatch
    // The answer scrolls the talk as it comes.
    _ = card.rests(within: 5)
    for _ in 0..<5 where !card.isHittable { app.swipeDown(velocity: .slow) }
    card.tap()
    shows("庭がある")
    shot("\(language)-opened")
  }

  /// Places come up on a map in the talk, and with a way to go, the way there can be opened.
  func testShowsPlacesOnAMap() throws {
    for (language, navigate, maps) in [
      ("ja", "道案内を始める", "地図で開く"), ("en", "Start directions", "Open in Maps"),
    ] {
      speak(language)
      let look: @Sendable (Data) -> [String] = { _ in
        Self.step(calls: [
          ("run", ["code": "return perula.find({kind: '店'}).map((c) => c.id).join(' ')"])
        ])
      }
      let show = { @Sendable (body: Data, more: [String: String]) in
        let ids = Self.output(body).trimmingCharacters(in: ["\""]).split(separator: " ").map(
          String.init)
        let at = ids.indices.map { $0 == 0 ? "10:00" : "" }
        let map = (["type": "map", "ids": ids, "at": at] as [String: Any]).merging(more) { $1 }
        return Self.step(calls: [("show", ["blocks": [map]])])
      }
      server.give(
        "/v1/turns",
        steps: [look, { show($0, ["by": "walk"]) }, look, { show($0, [:]) }])
      try begin(kept: true)
      for (said, button) in [("1", navigate), ("2", maps)] {
        say(said)
        let open = app.buttons.matching(identifier: "maps").matching(
          NSPredicate(format: "label == %@", button)
        ).firstMatch
        XCTAssertTrue(open.comes(within: 20), button)
        // Its tiles and the road come from the network, which a test does not wait on.
        sleep(5)
        shot("\(language)-map-\(said)")
      }
      XCTAssertTrue(any("川辺のホール").exists)
      app.terminate()
    }
  }

  /// None of the choices may fit, so an answer can be written where they are. Until it comes, what is done is told.
  func testAnswersAChoiceInOwnWords() throws {
    for (language, own, thinking, looking) in [
      ("ja", "自分で書く", "考えています", "カードを調べています"),
      ("en", "Write your own answer", "Thinking", "Looking through your cards"),
    ] {
      speak(language)
      server.give(
        "/v1/turns",
        steps: [
          { _ in
            Self.step(calls: [
              ("show", ["blocks": [["type": "choice", "options": ["11:00", "12:00"]]]])
            ])
          }, { _ in Self.step(calls: [("run", ["code": "return 1"])]) }, { _ in Self.step("OK") },
        ])
      try begin(kept: true)
      say("?")
      let field = app.textFields["own"]
      XCTAssertTrue(field.comes(within: 10))
      XCTAssertEqual(field.placeholderValue, own)
      shot("\(language)-own")
      field.tap()
      field.typeText("18:30")
      shot("\(language)-own-typed")
      server.delay = 3
      field.typeText("\n")
      shows(thinking)
      XCTAssertFalse(field.exists)
      shot("\(language)-thinking")
      shows(looking)
      shot("\(language)-looking")
      shows("OK")
      XCTAssertFalse(field.exists)
      let next = try XCTUnwrap(
        JSONSerialization.jsonObject(with: try XCTUnwrap(server.sent(to: "/v1/turns").last))
          as? [String: Any])
      XCTAssertEqual(next["said"] as? String, "18:30")
      server.delay = 0
      app.terminate()
    }
  }

  /// The agent's own words for what it does stand beside the shape of it, until the next.
  func testTellsWhatIsDoneInTheAgentsWords() throws {
    let looking = "先週のレシートを探しているよ", summing = "3人で割っているよ"
    server.give(
      "/v1/turns",
      steps: [
        { _ in Self.step(doing: ("look", looking), calls: [("run", ["code": "return 1"])]) },
        { _ in Self.step(doing: ("sum", summing), calls: [("run", ["code": "return 2"])]) },
        { _ in Self.step("OK") },
      ])
    try begin(kept: true)
    server.delay = 3
    say("?")
    shows("考えています")
    shows(looking)
    shot("ja-doing-look")
    shows(summing)
    shot("ja-doing-sum")
    shows("OK")
    XCTAssertFalse(any(summing).exists)
  }

  /// What the agent wrote down or over is shown even where it says nothing of it, and the person can take it back.
  func testShowsWhatIsRememberedAndTakesItBack() throws {
    for (language, words, memory, forget, gone, undo, other, was) in [
      ("ja", "わかった。", "辛いものは苦手", "忘れる", "忘れたこと", "元に戻す", "辛いのも平気", "前は: 辛いものは苦手"),
      (
        "en", "Got it.", "No spicy food", "Forget", "Forgotten", "Undo",
        "Spicy is fine", "Before: No spicy food"
      ),
    ] {
      speak(language)
      server.give(
        "/v1/turns",
        steps: [
          { _ in
            Self.step(calls: [
              ("run", ["code": "return perula.remember({about: 'me', text: '\(memory)'})"])
            ])
          },
          { _ in Self.step(words) },
          { _ in
            Self.step(calls: [
              (
                "run",
                [
                  "code":
                    "return perula.remember({id: perula.memories()[0].id, text: '\(other)'})"
                ]
              )
            ])
          }, { _ in Self.step("OK") },
        ])
      try begin(kept: false)
      say(memory)
      shows(words)
      let kept = app.buttons[forget]
      XCTAssertTrue(kept.comes(within: 10))
      shot("\(language)-remembered")
      kept.tap()
      shows(gone)
      XCTAssertFalse(kept.exists)
      shot("\(language)-forgotten")
      press(undo)
      XCTAssertTrue(kept.comes(within: 5))
      say("?!")
      shows("OK")
      let sent = try XCTUnwrap(
        JSONSerialization.jsonObject(with: try XCTUnwrap(server.sent(to: "/v1/turns").last))
          as? [String: Any])
      XCTAssertTrue((sent["overview"] as? String ?? "").contains(memory))
      shows(was)
      shot("\(language)-written-over")
      press(undo)
      XCTAssertTrue(any(was).waitForNonExistence(timeout: 5))
      XCTAssertFalse(any(other).exists)
      app.terminate()
    }
  }

  /// What the agent forgot by itself is told of, and can be put back.
  func testShowsWhatTheAgentForgot() throws {
    server.give(
      "/v1/turns",
      steps: [
        { _ in
          Self.step(calls: [
            ("run", ["code": "return perula.remember({about: 'me', text: '辛いものは苦手'})"])
          ])
        }, { _ in Self.step("わかった。") },
        { _ in
          Self.step(calls: [("run", ["code": "return perula.forget(perula.memories()[0].id)"])])
        }, { _ in Self.step("OK") },
      ])
    try begin(kept: false)
    say("辛いものは苦手")
    XCTAssertTrue(app.buttons["忘れる"].comes(within: 10))
    say("?!")
    shows("忘れたこと")
    XCTAssertFalse(app.buttons["忘れる"].exists)
    press("元に戻す")
    XCTAssertTrue(app.buttons["忘れる"].comes(within: 5))
  }

  /// What the person alone sees is changed at once, shown as it was and as it is, and put back with one press.
  func testChangesACardAndPutsItBack() throws {
    for (language, was, undo, undone) in [
      ("ja", "前は: ", "元に戻す", "取り消し済み"),
      ("en", "Before: ", "Undo", "Undone"),
    ] {
      speak(language)
      server.give(
        "/v1/turns",
        steps: [
          { _ in
            Self.step(calls: [
              (
                "run",
                [
                  "code": """
                  const [seats] = perula.find({text: '席順', kind: 'もの'});
                  perula.change(seats.id, {name: '席順を決める', fields: {席: 80, メモ: 'ABC'}});
                  perula.add({kind: 'やること', name: 'DEF', about: seats.id})
                  """
                ]
              )
            ])
          }, { _ in Self.step("OK") }, { _ in Self.step("OK!") },
        ])
      try begin(kept: true)
      say("?")
      shows(undo)
      shows("80")
      shows("席順を決める")
      shows(was + "席順を考える")
      shows("DEF")
      XCTAssertFalse(app.buttons["change"].exists)
      shot("\(language)-changed")
      press(undo)
      shows(undone)
      XCTAssertFalse(app.buttons[undo].exists)
      shot("\(language)-undone")
      say("?!")
      shows("OK!")
      let next = try XCTUnwrap(
        JSONSerialization.jsonObject(with: try XCTUnwrap(server.sent(to: "/v1/turns").last))
          as? [String: Any])
      let before = (next["earlier"] as? [[String: Any]])?.last?["answer"] as? String ?? ""
      XCTAssertTrue(before.contains("本人が元に戻した") && before.contains("DEF"), before)
      XCTAssertTrue((next["overview"] as? String ?? "").contains("もの"))
      app.terminate()
    }
  }

  /// What someone else sees too is changed only once the person says so, whatever Claude says of it.
  func testAsksBeforeOthersSeeAChange() throws {
    server.give(
      "/v1/turns",
      steps: [
        { _ in
          Self.step(calls: [
            (
              "run",
              [
                "code":
                  "perula.change(perula.find({text: '川辺', kind: 'もの'})[0].id, {fields: {メモ: 'ABC'}})"
              ]
            )
          ])
        }, { _ in Self.step("変えたよ、もう。") },
      ])
    try begin(kept: true)
    say("?")
    shows("ハルの画面も変わります")
    XCTAssertFalse(app.buttons["元に戻す"].exists)
    shot("ja-seen")
    app.buttons["change"].tap()
    XCTAssertTrue(app.buttons["元に戻す"].comes(within: 5))
    XCTAssertFalse(app.buttons["change"].exists)
    press("元に戻す")
    shows("取り消し済み")
  }

  /// Lets it at the calendar, and then at the notice an hour before. Each asks once on a simulator.
  private func allowCalendar(until done: String) {
    let board = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    let calendar = board.buttons["kTCCServiceCalendar-allow-button"].firstMatch
    // A new simulator can take a good ten seconds to ask, and one that was asked goes on at once.
    let end = Date.now.addingTimeInterval(60)
    while !calendar.comes(within: 1), !any(done).exists, .now < end {}
    if calendar.exists {
      calendar.tap()
      XCTAssertTrue(calendar.waitForNonExistence(timeout: 5))
    }
    let notices = board.alerts.buttons.element(boundBy: 1)
    if notices.comes(within: 4) { notices.tap() }
  }

  /// A plan is changed where it is and taken away, each only once the person says so, and comes back.
  func testChangesAPlanAndTakesItAway() throws {
    let find = "perula.find({kind: '予定', 始まる時: {from: '2031-01-16', to: '2031-01-16'}})"
    let steps = [
      "perula.add({kind: '予定', name: 'ABC', at: '2031-01-16T12:00'})",
      "perula.change(\(find)[0].id, {name: 'DEF', at: '2031-01-16T18:30', link: 'https://example.com/a'})",
      "perula.remove(\(find)[0].id)", "return \(find).map(({name}) => name)",
    ].flatMap { code -> [@Sendable (Data) -> [String]] in
      [{ _ in Self.step(calls: [("run", ["code": code])]) }, { _ in Self.step("OK") }]
    }
    server.give("/v1/turns", steps: steps)
    try begin(kept: true)
    say("1")
    app.buttons["change"].firstMatch.tap()
    allowCalendar(until: "元に戻す")
    shows("新しい予定")
    say("2")
    XCTAssertTrue(app.buttons["change"].comes(within: 10))
    shows("https://example.com/a")
    shot("ja-plan-asked")
    app.buttons["change"].tap()
    XCTAssertTrue(app.buttons["change"].waitForNonExistence(timeout: 10))
    say("3")
    XCTAssertTrue(app.buttons["change"].comes(within: 10))
    shows("カレンダーから消しますか？")
    shot("ja-plan-remove-asked")
    app.buttons["change"].tap()
    shows("予定から削除")
    shot("ja-plan-removed")
    app.buttons.matching(NSPredicate(format: "label CONTAINS '元に戻す'")).allElementsBoundByIndex
      .last?.tap()
    shows("取り消し済み")
    say("4")
    // The answers before said "OK" too, so that it shows says nothing of this one.
    let asked = Date.now
    while server.sent(to: "/v1/turns").count < 8, asked.timeIntervalSinceNow > -20 {
      usleep(100_000)
    }
    shows("OK")
    XCTAssertTrue(try Self.output(XCTUnwrap(server.sent(to: "/v1/turns").last)).contains("DEF"))
  }

  /// What a talk wrote on a thing is among its memos and can be put right there, and a pocket is laid as it was asked.
  func testWritesMemosAndLaysAPocket() throws {
    let find = "const it = perula.find({text: '川辺', kind: 'もの'})[0]; "
    let steps = [
      find
        + "perula.addMemo(it.id, 'ABC'); perula.addMemo(it.id, 'DEF')",
      find
        + "perula.lay(it.in, [{part: 'value', card: it.id, label: '費用', size: 'large'}, {part: 'notes', size: 'small'}, {part: 'album', size: 'small'}])",
      "return JSON.stringify(perula.find({text: '川辺', kind: 'もの'})[0].fields.記事)",
    ].flatMap { code -> [@Sendable (Data) -> [String]] in
      [{ _ in Self.step(calls: [("run", ["code": code])]) }, { _ in Self.step("OK") }]
    }
    server.give("/v1/turns", steps: steps)
    try begin(kept: true)
    say("1")
    // The pocket is seen by someone else too.
    shows("ハルの画面も変わります")
    app.buttons["change"].tap()
    shows("新しいメモ")
    say("2")
    shows("並べ方を変える")
    sleep(2)
    shot("ja-memo-by-talk")
    app.buttons["会話を閉じる"].firstMatch.tap()
    list()
    press("春の結婚式")
    shows("60 名で 380 万円から")
    shotAtRest("ja-pocket-laid-by-talk")
    // The value is put right where it stands.
    app.buttons["value"].firstMatch.tap()
    let cost = any("60 名で 380 万円から")
    XCTAssertTrue(cost.comes(within: 5))
    cost.tap()
    cost.typeText("JKL")
    shot("ja-value-changed")
    press("完了")
    let value = app.buttons.matching(
      NSPredicate(format: "identifier == 'value' AND label CONTAINS 'JKL'"))
    XCTAssertTrue(value.firstMatch.comes(within: 5))
    pressInside("川辺のホール")
    // A swipe goes from one side to the other, as the bar does. The page is to be there first.
    XCTAssertTrue(app.buttons["memos"].firstMatch.rests(within: 10))
    app.swipeLeft()
    shows("DEF")
    XCTAssertTrue(app.buttons["memos"].firstMatch.isSelected)
    shotAtRest("ja-memos")
    app.swipeRight()
    XCTAssertTrue(app.buttons["memoMenu"].waitForNonExistence(timeout: 5))
    XCTAssertTrue(app.buttons["facts"].firstMatch.isSelected)
    app.buttons["memos"].firstMatch.tap()
    shows("DEF")
    // The newest stands first. Asked on the way if it can be hit, it is tapped at its corner from then on.
    let menu = app.buttons["memoMenu"].firstMatch
    XCTAssertTrue(menu.rests(within: 10))
    menu.tap()
    // The button at the top of the page has the same name.
    let edit = app.buttons.matching(NSPredicate(format: "label == '直す' AND identifier == 'pencil'"))
    XCTAssertTrue(edit.firstMatch.canBeHit(within: 10))
    edit.firstMatch.tap()
    let editor = app.textViews["memo"]
    XCTAssertTrue(editor.comes(within: 5))
    XCTAssertEqual(editor.value as? String, "DEF")
    editor.typeText("GHI")
    shot("ja-memo-typed")
    keepMemo()
    shows("DEFGHI")
    app.buttons["writeMemo"].firstMatch.tap()
    XCTAssertTrue(editor.comes(within: 5))
    XCTAssertFalse(app.buttons["keepMemo"].firstMatch.isEnabled)
    editor.typeText("JKL https://example.com/a")
    keepMemo()
    // The card of the link, and not the words it is in.
    let card = NSPredicate(format: "label CONTAINS 'example.com' AND NOT label CONTAINS 'JKL'")
    XCTAssertTrue(
      app.descendants(matching: .any).matching(card).firstMatch.waitForExistence(timeout: 10))
    shotAtRest("ja-memo-link")
    // One that was taken away comes back.
    app.buttons["memoMenu"].firstMatch.tap()
    choose("消す")
    shows("削除したメモ")
    XCTAssertFalse(any("JKL https").exists)
    shot("ja-memo-gone")
    app.buttons["元に戻す"].firstMatch.tap()
    shows("JKL https")
    app.buttons["facts"].firstMatch.tap()
    shotAtRest("ja-memo-facts")
    XCTAssertTrue(app.wordField.comes(within: 5))
    say("3")
    let asked = Date.now
    while server.sent(to: "/v1/turns").count < 6, asked.timeIntervalSinceNow > -20 {
      usleep(100_000)
    }
    let told = try Self.output(XCTUnwrap(server.sent(to: "/v1/turns").last))
    XCTAssertTrue(told.contains("ABC") && told.contains("GHI"), told)
  }

  /// The cards that a deleted thing points to are asked about once, and stay unless the person says so.
  func testDeletesAThingAndLeavesTheOthers() throws {
    let sample = try XCTUnwrap(
      Bundle(for: HomeTests.self).url(forResource: "Files", withExtension: nil))
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.copyItem(at: sample, to: folder)
    let shops = ["みなと書店", "丘の上のパン工房", "風見鶏の喫茶室"]
    let thing: [String: Any] = [
      "id": UUID().uuidString, "at": 788_000_000, "text": "週末に回る店", "tries": 0,
      "state": "settled", "pictures": [String](),
      "shops": shops.map {
        ["id": UUID().uuidString, "name": $0, "isSure": true] as [String: Any]
      },
      "filed": [
        "project": "AAAAAAAA-0000-4000-8000-000000000001", "kind": "店",
        "facts": [["name": "ひとこと", "text": "三軒とも歩いて回れる", "source": "written"]],
      ] as [String: Any],
    ]
    let file = folder.appending(path: "kept.json")
    let old = try JSONSerialization.jsonObject(with: Data(contentsOf: file))
    let things = try XCTUnwrap(old as? [[String: Any]]) + [thing]
    try JSONSerialization.data(withJSONObject: things).write(to: file)
    app.launchEnvironment["PERULA_FILES"] = folder.path
    app.launch()
    XCTAssertTrue(app.wordField.comes(within: 20))
    list()
    press("春の結婚式")
    pressInside("週末に回る店")
    shows("三軒とも歩いて回れる")
    app.buttons["直す"].firstMatch.tap()
    shows("種類")
    XCTAssertFalse(app.buttons["残す"].exists, "nothing was changed yet")
    shotAtRest("ja-sort")
    // The page behind has the same words, and can't be hit.
    let facts = app.buttons.matching(NSPredicate(format: "label CONTAINS '三軒とも歩いて回れる'"))
    try XCTUnwrap(facts.allElementsBoundByIndex.first { $0.isHittable }).tap()
    XCTAssertTrue(app.keyboards.firstMatch.comes(within: 10))
    app.typeText("よ")
    press("完了")
    shotAtRest("ja-sort-changed")
    let keep = app.buttons["残す"].firstMatch
    keep.tap()
    XCTAssertTrue(keep.waitForNonExistence(timeout: 10))
    shows("三軒とも歩いて回れるよ")
    app.buttons["直す"].firstMatch.tap()
    press("消す")
    let only = app.buttons["これだけ消す"].firstMatch
    XCTAssertTrue(only.comes(within: 10))
    XCTAssertTrue(app.buttons["つながるカード 3 枚も消す"].exists)
    for shop in shops { shows(shop) }
    shotAtRest("ja-delete-others")
    only.tap()
    XCTAssertTrue(any("週末に回る店").waitForNonExistence(timeout: 10))
    // Each shop is a thing of its own now, and what had nothing to do with it is as it was.
    // The newest is on top, and what is further down is only there once it is scrolled to.
    for name in ["川辺のホール"] + shops.reversed() {
      for _ in 0..<5 where !any(name).exists { app.swipeUp(velocity: .slow) }
      shows(name)
    }
    shotAtRest("ja-delete-others-left")
  }

  private static let way = "架空駅から徒歩5分"
  private static let address = "架空県青葉市大字岬字灯台下1234番地5 青葉中央ビルディング 12階"

  private static func shop(_ name: String, _ address: String) -> [String: Any] {
    [
      "id": UUID().uuidString, "name": name, "isSure": true, "address": address,
      "station": "架空駅から約300m", "latitude": 35.1, "longitude": 139.2,
    ]
  }
  /// A thing with these shops, in the pocket unless it is loose.
  private static func place(_ name: String, _ shops: [[String: Any]], isLoose: Bool = false)
    -> [String: Any]
  {
    var thing: [String: Any] = [
      "id": UUID().uuidString, "at": 788_000_000, "text": name, "tries": 0, "state": "settled",
      "pictures": [String](), "shops": shops,
    ]
    if isLoose {
      thing["shelf"] = "行きたい所"
    } else {
      thing["filed"] =
        [
          "project": "AAAAAAAA-0000-4000-8000-000000000001", "kind": "店",
          "facts": [["name": "場所", "text": way, "source": "written"]],
        ] as [String: Any]
    }
    return thing
  }
  /// Opens the pocket of these things, and then the first of them.
  private func open(_ things: [[String: Any]], in pocket: String = "春の結婚式") throws {
    let folder = try Samples.copy(to: .temporaryDirectory.appending(path: "\(UUID())"))
    try Data(Self.json(things).utf8).write(to: folder.appending(path: "kept.json"))
    app.launchEnvironment["PERULA_FILES"] = folder.path
    app.launch()
    XCTAssertTrue(app.wordField.comes(within: 20))
    list()
    press(pocket)
    pressInside(try XCTUnwrap(things.first?["text"] as? String))
  }
  /// The line of the place. The page behind a sheet has one too, which can't be hit.
  private func placeLine() throws -> XCUIElement {
    let lines = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '場所'"))
    XCTAssertTrue(lines.firstMatch.comes(within: 10))
    XCTAssertTrue(lines.firstMatch.rests(within: 5))
    return try XCTUnwrap(lines.allElementsBoundByIndex.first { $0.isHittable })
  }

  func testOpensTheMapFromAnAddressAndChangesIt() throws {
    let maps = XCUIApplication(bundleIdentifier: "com.apple.Maps")
    maps.terminate()
    try open([Self.place("あおば食堂", [Self.shop("あおば食堂", Self.address)])])
    shows(Self.address)
    XCTAssertFalse(any(Self.way).exists)
    shotAtRest("ja-address")
    try placeLine().tap()
    XCTAssertTrue(maps.wait(for: .runningForeground, timeout: 20))
    // One app slides over the other, and a tap meanwhile is lost.
    sleep(2)
    app.activate()
    sleep(2)
    let edit = app.buttons["直す"].firstMatch
    XCTAssertTrue(edit.canBeHit(within: 10))
    edit.tap()
    shows("種類")
    try placeLine().tap()
    XCTAssertTrue(app.keyboards.firstMatch.comes(within: 10))
    let new = "架空県青葉市港町4-5"
    app.typeText(
      String(repeating: XCUIKeyboardKey.delete.rawValue, count: Self.way.count) + new)
    press("完了")
    let keep = app.buttons["残す"].firstMatch
    keep.tap()
    XCTAssertTrue(keep.waitForNonExistence(timeout: 10))
    XCTAssertTrue(try placeLine().label.contains(new))
    XCTAssertFalse(any(Self.address).exists)
    shotAtRest("ja-address-changed")
  }

  func testChangesAPlaceThatHasNoAddress() throws {
    let maps = XCUIApplication(bundleIdentifier: "com.apple.Maps")
    maps.terminate()
    try open([Self.place("あおば食堂", [])])
    let line = try placeLine()
    XCTAssertTrue(line.label.contains(Self.way))
    line.tap()
    XCTAssertTrue(app.keyboards.firstMatch.comes(within: 10))
    XCTAssertNotEqual(maps.state, .runningForeground)
    shotAtRest("ja-no-address")
  }

  func testShowsTheAddressOfEachShop() throws {
    let shops = [
      Self.shop("あおば食堂", Self.address), Self.shop("みなと書店", "架空県青葉市港町4-5"),
    ]
    try open([Self.place("週末に回る店", shops)])
    shows(Self.address)
    shows("架空県青葉市港町4-5")
    shotAtRest("ja-addresses")
  }

  func testShowsTheAddressOfWhatIsInNoPocket() throws {
    for (name, shops) in [
      ("あおば食堂", [Self.shop("あおば食堂", Self.address)]),
      (
        "週末に回る店",
        [Self.shop("あおば食堂", Self.address), Self.shop("みなと書店", "架空県青葉市港町4-5")]
      ),
    ] {
      try open([Self.place(name, shops, isLoose: true)], in: "行きたい所")
      shows(Self.address)
      shotAtRest("ja-loose-\(shops.count)")
      app.terminate()
    }
  }

  /// A pocket is made with something in it and gets another day, at once. What is in it goes only when the person says so.
  func testMakesAPocketAndChangesItsDay() throws {
    let steps = [
      "const it = perula.add({kind: 'ノート', name: 'ABC', date: '2031-01-16'}); perula.add({kind: 'もの', name: 'DEF', in: it.id})",
      "perula.change(perula.find({kind: 'ノート', name: 'ABC'})[0].id, {date: '2031-02-03'})",
      "perula.remove(perula.find({kind: 'もの', name: 'DEF'})[0].id)",
      "return [perula.find({kind: 'ノート', name: 'ABC'})[0].fields.日付, perula.find({name: 'DEF'}).length]",
    ].flatMap { code -> [@Sendable (Data) -> [String]] in
      [{ _ in Self.step(calls: [("run", ["code": code])]) }, { _ in Self.step("OK") }]
    }
    server.give("/v1/turns", steps: steps)
    try begin(kept: true)
    say("1")
    shows("新しいポケット")
    shows("新しいもの")
    sleep(2)
    shot("ja-pocket-made")
    say("2")
    shows("2月3日")
    say("3")
    XCTAssertTrue(app.buttons["change"].comes(within: 10))
    shot("ja-thing-remove-asked")
    app.buttons["change"].tap()
    shows("削除")
    say("4")
    let asked = Date.now
    while server.sent(to: "/v1/turns").count < 8, asked.timeIntervalSinceNow > -20 {
      usleep(100_000)
    }
    let told = try Self.output(XCTUnwrap(server.sent(to: "/v1/turns").last))
    XCTAssertTrue(told.contains("2031-02-03") && told.contains("0"))
  }

  /// Nothing goes to the calendar before the person says so.
  func testAsksBeforeAPlan() throws {
    let plan: @Sendable (Data) -> [String] = { _ in
      Self.step(calls: [
        ("run", ["code": "perula.add({kind: '予定', name: 'ABC', at: '2031-01-16T12:00'})"])
      ])
    }
    for (language, yes, no, dropped, undo, undone) in [
      ("ja", "入れる", "入れない", "取りやめ", "元に戻す", "取り消し済み"),
      ("en", "Add", "Don't Add", "Canceled", "Undo", "Undone"),
    ] {
      speak(language)
      server.give(
        "/v1/turns", steps: [plan, { _ in Self.step("OK") }, plan, { _ in Self.step("OK!") }])
      try begin(kept: true)
      say("?")
      XCTAssertTrue(app.buttons[yes].comes(within: 10))
      shows("ABC")
      shows("2031")
      shot("\(language)-asked")
      press(no)
      shows(dropped)
      XCTAssertFalse(app.buttons[yes].exists)
      say("?!")
      XCTAssertTrue(app.buttons[yes].comes(within: 10))
      press(yes)
      allowCalendar(until: undo)
      shows(undo)
      shot("\(language)-planned")
      press(undo)
      shows(undone)
      app.terminate()
    }
  }

  /// Several are asked about at once. What is left out stays as it is, and the rest is done.
  func testLeavesOutOneOfSeveral() throws {
    server.give(
      "/v1/turns",
      steps: [
        { _ in
          Self.step(calls: [
            (
              "run",
              [
                "code": """
                perula.add({kind: '予定', name: 'ABC', at: '2031-01-16T12:00'});
                perula.change(perula.find({text: '川辺', kind: 'もの'})[0].id, {fields: {メモ: 'DEF'}});
                perula.add({kind: 'やること', name: 'GHI'})
                """
              ]
            )
          ])
        }, { _ in Self.step("OK") },
      ])
    try begin(kept: true)
    say("?")
    let asked = app.buttons.matching(identifier: "asked")
    XCTAssertTrue(asked.element(boundBy: 2).comes(within: 10))
    XCTAssertFalse(app.wordField.exists)
    XCTAssertEqual(app.buttons["change"].label, "3件とも変える")
    shot("ja-several-asked")
    let plan = asked.matching(NSPredicate(format: "label CONTAINS 'ABC'")).firstMatch
    plan.tap()
    XCTAssertFalse(plan.isSelected)
    XCTAssertEqual(app.buttons["change"].label, "2件を変える")
    shot("ja-several-one-left-out")
    app.buttons["change"].tap()
    XCTAssertTrue(app.buttons["元に戻す"].comes(within: 5))
    shows("取りやめ")
    shows("新しいやること")
    XCTAssertTrue(app.wordField.comes(within: 5))
    shot("ja-several-done")
    press("元に戻す")
    shows("取り消し済み")
  }

  /// An answer that is left before it is whole changes no card, and says so.
  func testChangesNothingWhenTheAnswerIsLeft() throws {
    server.give(
      "/v1/turns",
      steps: [
        { _ in
          Self.step(calls: [("run", ["code": "perula.add({kind: 'やること', name: 'ABC'})"])])
        }, { _ in Self.step("OK") }, { _ in Self.step("OK!") },
      ])
    try begin(kept: true)
    server.delay = 3
    say("?")
    let asked = Date.now
    while server.sent(to: "/v1/turns").count < 2, asked.timeIntervalSinceNow > -20 {
      Thread.sleep(forTimeInterval: 0.1)
    }
    XCTAssertEqual(server.sent(to: "/v1/turns").count, 2)
    shows("変える内容をまとめています")
    shot("ja-changing")
    server.delay = 0
    say("?!")
    shows("OK!")
    shows("取りやめ")
    XCTAssertFalse(app.buttons["元に戻す"].exists)
  }

  /// Left for a new talk while the answer still comes, what was changed until then is shown there.
  func testTellsInTheNewTalkWhatTheLastOneChanged() throws {
    server.give(
      "/v1/turns",
      steps: [
        { _ in Self.step("やあ。") },
        { _ in
          Self.step(calls: [
            ("run", ["code": "return perula.remember({about: 'me', text: '辛いものは苦手'})"])
          ])
        }, { _ in Self.step("わかった。") },
      ])
    try begin(kept: false)
    say("こんにちは")
    shows("やあ。")
    server.delay = 3
    say("?!")
    let asked = Date.now
    while server.sent(to: "/v1/turns").count < 3, asked.timeIntervalSinceNow > -20 {
      Thread.sleep(forTimeInterval: 0.1)
    }
    XCTAssertEqual(server.sent(to: "/v1/turns").count, 3)
    app.buttons["新しい会話"].tap()
    shows("辛いものは苦手")
    XCTAssertTrue(app.buttons["忘れる"].isEnabled)
    XCTAssertFalse(any("?!").exists)
  }

  // MARK: Talks from before the agent

  /// Leaves a talk behind whose last answer has this in it.
  private func leave(_ bit: [String: Any]) throws {
    let sample = try XCTUnwrap(
      Bundle(for: HomeTests.self).url(forResource: "Files", withExtension: nil))
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.copyItem(at: sample, to: folder)
    let talk: [String: Any] = [
      "numbers": [Any](), "earlier": [Any](), "at": 788_000_000,
      "messages": [
        ["id": 1, "kind": ["said": ["_0": "次は？"]]],
        ["id": 2, "kind": ["answer": ["_0": [["words": ["_0": "そうだね。"]], bit]]]],
      ],
    ]
    try JSONSerialization.data(withJSONObject: ["all": talk]).write(
      to: folder.appending(path: "talks.json"))
    app.launchEnvironment["PERULA_FILES"] = folder.path
    app.launch()
    XCTAssertTrue(app.wordField.comes(within: 20))
    app.wordField.tap()
    press(app.launchArguments.contains("(ja)") ? "前の続きを話す" : "Go On Talking")
    shows("そうだね。")
  }
  private func piece(_ view: [String: Any], _ buttons: [[String: Any]] = []) -> [String: Any] {
    ["piece": ["_0": ["type": "piece", "view": view, "buttons": buttons]]]
  }
  private func card(_ inside: [String: Any], _ state: String = "set") -> [String: Any] {
    ["part": "card", "id": "a", "state": state, "children": [inside]]
  }

  func testDoesWhatAButtonOfAnOldTalkSays() throws {
    try leave(
      piece(
        card(["part": "text", "text": "会場に電話"]),
        [["text": "やることに入れる", "deed": ["does": "todo", "title": "会場に電話"]]]))
    press("やることに入れる")
    shows("新しいやること")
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
    XCTAssertFalse(server.requests.contains { $0.contains("/v1/turns") })
  }

  /// A small screen of an old talk still counts, and what its button says is asked of the agent.
  func testPressesAScreenOfAnOldTalk() throws {
    for (language, left, button, settled) in [
      ("ja", "残り", "これを買う", "海の図鑑を買う"), ("en", "Left", "Buy These", "Buy Sea Book"),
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
      server.give("/v1/turns", steps: [{ _ in Self.step("OK") }])
      try leave(["tool": ["_0": ["made": Self.json(made), "data": Self.json(data)]]])
      shows("\(left) -200")
      press(tea)
      shows("\(left) 2,200")
      shot("\(language)-tool-pressed")
      press(button)
      shows(settled)
      shows("OK")
      let sent = try XCTUnwrap(
        JSONSerialization.jsonObject(with: try XCTUnwrap(server.sent(to: "/v1/turns").last))
          as? [String: Any])
      XCTAssertEqual(sent["said"] as? String, settled)
      app.terminate()
    }
  }

  /// A talk is words of one size.
  func testAnswersInWordsOfOneSize() throws {
    for (language, asked, words) in [
      ("ja", "どっちがいいと思う？", "川辺のほうかな。窓が大きくて、昼がきれいそう。"),
      ("en", "Which one do you like?", "The river one, I think. Big windows, lovely by day."),
    ] {
      speak(language)
      server.give("/v1/turns", steps: [{ _ in Self.step(words) }])
      try begin(kept: true)
      say(asked)
      shows(String(words.suffix(8)))
      Thread.sleep(forTimeInterval: 1)
      shot("\(language)-words")
      // In one piece, with its marks: no sentence of it was set apart.
      XCTAssertTrue(app.staticTexts[words].exists, words)
      app.terminate()
    }
  }

  /// What is only to be looked at in an old talk has nothing to press under it.
  func testAnOldPieceAsksOnlyWhereItAsked() throws {
    let text = ["part": "text", "text": "60"]
    // As deep as a press can lie.
    let deep = ["scroll", "grid", "row", "column"].reduce(
      ["part": "choices", "options": ["60", "80"]] as [String: Any]
    ) { inside, box in
      ["part": box, "columns": 2, "children": [inside]]
    }
    for (view, asks) in [(card(text), false), (card(text, "tentative"), true), (card(deep), true)] {
      try leave(piece(view))
      XCTAssertEqual(app.buttons["書く"].comes(within: 2), asks)
      app.terminate()
    }
  }

  /// A piece may name a day and no hour. The day must be there to go on from, in a language no words are read in.
  func testAPlanOfOnlyADayKeepsIt() throws {
    speak("en")
    try leave(
      piece(
        card(["part": "text", "text": "Visit the hall"]),
        [
          [
            "text": "Choose a time",
            "deed": ["does": "plan", "title": "Visit the hall", "at": "2027-01-16"],
          ]
        ]))
    press("Choose a time")
    shows("Visit the hall")
    shows("Jan 16")
    shows("9:00")
    shot("en-day")
  }

  /// Nothing of what was said leaves before a yes, nor after a no.
  func testSendsNothingWithoutAYes() throws {
    for (language, ask, no, off) in [
      ("ja", "送ってもいいですか？", "送らない", "Claude に送るのを切ってあります"),
      ("en", "Is it OK to send", "Don't Send", "Sending to Claude is off"),
    ] {
      speak(language)
      app.launchArguments = Array(app.launchArguments.prefix(4))
      try begin(kept: false)
      say("?!")
      shows(ask)
      shot("\(language)-consent")
      XCTAssertFalse(server.requests.contains { $0.contains("/v1/turns") })
      press(no)
      shows(off)
      XCTAssertFalse(server.requests.contains { $0.contains("/v1/turns") })
      app.terminate()
    }
  }

  /// All that would be sent can be read, also where it doesn't fit at once.
  func testShowsAllThatIsAskedAbout() throws {
    for (language, size, asked, last, no) in [
      ("en", "L", "Is it OK to send", "You can turn this off", "Don't Send"),
      ("ja", "L", "送ってもいいですか？", "いつでも切れます", "送らない"),
      ("ja", "AccessibilityXL", "送ってもいいですか？", "いつでも切れます", "送らない"),
    ] {
      speak(language)
      app.launchArguments =
        Array(app.launchArguments.prefix(4)) + [
          "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategory\(size)",
        ]
      try begin(kept: false)
      say("?!")
      let button = app.buttons[no].firstMatch
      XCTAssertTrue(button.comes(within: 10) && button.isHittable)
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
    press("Menu")
    press("Connected people")
    press("Disconnect")
    shows("Disconnect from ハル?")
    shot("en-disconnect")
    XCTAssertEqual(app.buttons.matching(identifier: "Disconnect").count, 2)
    XCTAssertLessThan(app.buttons.matching(identifier: "Cancel").count, 2)
  }

  /// The number at the head of a pocket is put there by talking, and tells what it was made of.
  func testPutsANumberAtTheHeadOfAPocket() throws {
    let code = """
      const book = perula.find({kind: 'ノート', text: '会計'})[0];
      return perula.tally(book.id, {
        label: '今月の店', how: '店のある記録を月ごとに足しています', unit: '円',
        tables: {r: {find: {in: book.id}, take: {yen: '合計', day: '日時'}}},
        value: 'sum(i in r, i.yen, month(i.day) == month(today))'})
      """
    server.give(
      "/v1/turns",
      steps: [
        { _ in Self.step(calls: [("run", ["code": code])]) }, { _ in Self.step("OK") },
      ])
    try begin(kept: true)
    say("1")
    shows("上の数字を変える")
    shot("ja-tally-by-talk")
    app.buttons["会話を閉じる"].firstMatch.tap()
    list()
    press("会計")
    let tally = app.buttons["tally"].firstMatch
    XCTAssertTrue(tally.comes(within: 10))
    XCTAssertTrue(tally.label.contains("今月の店") && tally.label.contains("2,480"), tally.label)
    shotAtRest("ja-tally")
    tally.tap()
    shows("店のある記録を月ごとに足しています")
    shows("数えたもの: 1 件")
    shotAtRest("ja-tally-made-of")
    press("前の月")
    shows("数えたもの: 0 件")
    app.buttons["このポケットのメニュー"].firstMatch.tap()
    choose("上の数字を外す")
    XCTAssertTrue(tally.waitForNonExistence(timeout: 5))
    shows("この月の記録はありません。")
  }

  /// A notebook is a pocket like the others: its records are looked for and its fields changed from its page.
  func testOpensANotebookAsAPocket() throws {
    try begin(kept: true)
    list()
    press("会計")
    shows("マルヤマ")
    shotAtRest("ja-notebook-page")
    app.buttons["name"].firstMatch.tap()
    let name = app.textFields["name"].firstMatch
    XCTAssertTrue(name.comes(within: 5) && name.hasKeyboard(within: 5))
    name.typeText("と旅")
    press("完了")
    shows("会計と旅")
    press("前の月")
    XCTAssertTrue(any("マルヤマ").waitForNonExistence(timeout: 5))
    shows("この月の記録はありません。")
    let search = app.textFields["探す"].firstMatch
    search.tap()
    search.typeText("マルヤマ")
    shows("¥2,480")
    sleep(1)
    shot("ja-notebook-search")
    let found = app.buttons.matching(NSPredicate(format: "label CONTAINS '¥2,480'")).firstMatch
    XCTAssertLessThanOrEqual(found.frame.maxY, app.keyboards.firstMatch.frame.minY)
    XCTAssertFalse(app.wordField.exists)
    // With the keyboard up, the field lies in the middle, and pulled down it closes the pocket.
    search.typeText("\n")
    XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
    XCTAssertTrue(app.wordField.comes(within: 5))
    shot("ja-notebook-searched")
    let menu = app.buttons["このポケットのメニュー"].firstMatch
    for _ in 0..<3 where !menu.canBeHit(within: 2) { app.swipeDown(velocity: .slow) }
    menu.tap()
    choose("項目を変える")
    shows("会計と旅ノートの項目")
    shotAtRest("ja-notebook-fields")
  }

  /// From the money kept to a record, and on to splitting it, in both languages.
  func testSplitsAReceiptAgain() throws {
    for (language, split, how, one) in [
      ("ja", "分け方を変える", "誰と、どう分けますか", "川辺のホール"),
      ("en", "Change the Split", "Who's splitting it", "川辺のホール"),
    ] {
      speak(language)
      try begin(kept: true)
      list(language)
      press("会計")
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
      list(language)
      press("春の結婚式")
      pressInside(one)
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

  /// A thing that Claude is shown leads to its app, and one that only a person is shown does not.
  func testLeadsToTheAppOfAnAgentThatSeesTheThing() throws {
    let folder = try Samples.copy(to: .temporaryDirectory.appending(path: "\(UUID())"))
    app.launchEnvironment["PERULA_FILES"] = folder.path
    for isClaude in [false, true] {
      if isClaude {
        let file = folder.appending(path: "together.json")
        var all = try XCTUnwrap(
          JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        var who = try XCTUnwrap(all["companions"] as? [[String: Any]])
        who[0].merge(["name": "Claude", "agent": ["canWrite": true]]) { $1 }
        all["companions"] = who
        try JSONSerialization.data(withJSONObject: all).write(to: file)
      }
      app.launch()
      XCTAssertTrue(app.wordField.comes(within: 20))
      list()
      press("春の結婚式")
      pressInside("川辺のホール")
      XCTAssertTrue(app.buttons["元のページ"].comes(within: 10))
      let button = app.buttons["talkApp-claude"]
      XCTAssertEqual(button.exists, isClaude)
      if isClaude {
        XCTAssertEqual(button.label, "Claude で開く")
        shotAtRest("ja-talk-app")
      }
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
