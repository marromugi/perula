import XCTest

/// The car: the drives it leaves, how it is connected, and what is asked for with it.
@MainActor final class CarTests: XCTestCase {
  private let app = XCUIApplication()
  private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
  private var server: StubServer!
  private var folder: URL!

  override func setUp() async throws {
    continueAfterFailure = false
    server = try StubServer()
    folder = .temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    app.launchEnvironment = [
      "PERULA_HOME": "1", "PERULA_SERVER": await server.start(), "PERULA_TOKEN": "made-up",
      "PERULA_FILES": folder.path,
    ]
  }
  override func tearDown() async throws {
    server.stop()
    try FileManager.default.removeItem(at: folder)
  }

  private func begin(_ language: String = "ja") {
    app.launchArguments = [
      "-AppleLanguages", "(\(language))", "-AppleLocale", language == "ja" ? "ja_JP" : "en_US",
      "-maySend-words", "<true/>",
    ]
    app.launch()
    XCTAssertTrue(app.textFields.firstMatch.waitForExistence(timeout: 20))
  }
  /// Opens where the person has been again, with what the app kept.
  private func reopen() {
    app.terminate()
    app.launchEnvironment["PERULA_FILES"] = nil
    begin()
    press("ポケット")
    press("メニュー")
    press("行った所")
    XCTAssertTrue(app.buttons["前の日"].waitForExistence(timeout: 10))
  }
  /// The setting outlives a test, and one that was stopped may have left it either way.
  private func keepStays(_ isOn: Bool) {
    let off = any("いまは残していません")
    guard off.waitForExistence(timeout: 2) == isOn else { return }
    press("行った所の設定")
    press("行った所を残す")
    XCTAssertTrue(
      isOn ? off.waitForNonExistence(timeout: 5) : off.waitForExistence(timeout: 5))
  }
  private func any(_ words: String) -> XCUIElement {
    app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", words))
      .firstMatch
  }
  /// The steps name the actions too, so the line of the last signal is looked at by itself.
  private func showsSignal(_ words: String) {
    let line = app.descendants(matching: .any).matching(
      NSPredicate(format: "label BEGINSWITH '最後に届いた知らせ' AND label CONTAINS %@", words)
    ).firstMatch
    XCTAssertTrue(line.waitForExistence(timeout: 10), words)
  }
  private func shows(_ words: String) {
    XCTAssertTrue(any(words).waitForExistence(timeout: 10), words)
  }
  private func press(_ words: String) {
    let button = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
    XCTAssertTrue(button.waitForExistence(timeout: 10), words)
    _ = button.wait(for: \.isHittable, toEqual: true, timeout: 2)
    button.tap()
  }
  private func notice(_ words: String) -> XCUIElement {
    springboard.descendants(matching: .any).matching(
      NSPredicate(format: "identifier == 'NotificationShortLookView' AND label CONTAINS %@", words)
    ).firstMatch
  }
  /// On a busy Mac the banner may be gone before the tap that led to it returns, but Notification Center has it.
  private func hasCome(_ words: String) -> Bool {
    if notice(words).waitForExistence(timeout: 45) { return true }
    let top = springboard.coordinate(withNormalizedOffset: .init(dx: 0.3, dy: 0))
    top.press(
      forDuration: 0.1,
      thenDragTo: springboard.coordinate(withNormalizedOffset: .init(dx: 0.3, dy: 0.9)))
    defer { XCUIDevice.shared.press(.home) }
    return springboard.descendants(matching: .any).matching(
      NSPredicate(format: "label CONTAINS %@", words)
    ).firstMatch.waitForExistence(timeout: 10)
  }
  /// Asks for it as it is understood, and allows notifications.
  private func ask(_ words: String) {
    app.textFields.firstMatch.tap()
    app.textFields.firstMatch.typeText(words + "\n")
    press("頼む")
    let allow = springboard.buttons["許可"].firstMatch
    if allow.waitForExistence(timeout: 5) { allow.tap() }
    XCTAssertTrue(app.buttons["頼む"].waitForNonExistence(timeout: 10))
  }
  private func shot(_ name: String) {
    let shot = XCTAttachment(screenshot: app.screenshot())
    (shot.name, shot.lifetime) = (name, .keepAlways)
    add(shot)
  }

  private func keep(_ name: String, _ value: Any) throws {
    try JSONSerialization.data(withJSONObject: value).write(
      to: folder.appending(path: "\(name).json"))
  }
  private func stay(_ name: String, _ from: Date, _ to: Date, north: Double) -> [String: Any] {
    [
      "id": UUID().uuidString, "latitude": 35.68 + north, "longitude": 139.76, "accuracy": 20,
      "from": from.timeIntervalSinceReferenceDate, "to": to.timeIntervalSinceReferenceDate,
      "name": name,
    ]
  }
  private func drive(_ from: Date, _ to: Date?) -> [String: Any] {
    var drive: [String: Any] = [
      "id": UUID().uuidString, "from": from.timeIntervalSinceReferenceDate,
    ]
    drive["to"] = to?.timeIntervalSinceReferenceDate
    return drive
  }
  /// Yesterday from home to the shop and on by car, and today still driving.
  private func keepTwoDays() throws {
    let calendar = Calendar.current
    let day = try XCTUnwrap(
      calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: .now)))
    func at(_ hour: Int, _ minute: Int) throws -> Date {
      try XCTUnwrap(calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day))
    }
    try keep(
      "stays",
      [
        "all": [
          stay("家", try at(0, 10), try at(9, 10), north: 0),
          stay("スーパー", try at(9, 42), try at(10, 20), north: 0.02),
          stay("公園", try at(11, 0), try at(12, 0), north: 0.03),
        ], "gone": [],
      ])
    try keep(
      "drives",
      [
        "all": [
          drive(try at(9, 12), try at(9, 40)), drive(Date.now.addingTimeInterval(-480), nil),
        ],
        "gone": [],
      ])
    try keep(
      "car",
      ["kind": "started", "at": Date.now.addingTimeInterval(-480).timeIntervalSinceReferenceDate])
  }

  func testShowsDrivesAmongTheStops() throws {
    try keepTwoDays()
    for (language, menu, title, before, going, drive, moving, more, connect, last) in [
      (
        "ja", "メニュー", "行った所", "前の日", "運転中 ", "運転 9:12〜9:40(28分)", "移動 40分", "行った所の設定", "車とつなぐ",
        "「運転を始めた」"
      ),
      (
        "en", "Menu", "Where you've been", "Previous day", "Driving ", "Drive 9:12", "On the move",
        "Settings for where", "Connect your car", "“Started Driving”"
      ),
    ] {
      begin(language)
      press(language == "ja" ? "ポケット" : "Pocket")
      press(menu)
      press(title)
      shows(going)
      shot("\(language)-driving")
      press(before)
      shows(drive)
      shows(moving)
      // The drive says how they got there, so only the way without one is said.
      XCTAssertEqual(
        app.staticTexts.matching(
          NSPredicate(format: "label BEGINSWITH %@", language == "ja" ? "移動" : "On the move")
        ).count, 1)
      shot("\(language)-drives")
      press(more)
      press(connect)
      shows(last)
      shot("\(language)-car")
      app.terminate()
    }
  }

  func testDeletesTheDrivesOfADay() throws {
    try keepTwoDays()
    begin()
    press("ポケット")
    press("メニュー")
    press("行った所")
    press("前の日")
    shows("運転 9:12〜9:40(28分)")
    press("行った所の設定")
    press("この日の記録を消す")
    app.buttons["消す"].firstMatch.tap()
    shows("この日の記録はありません")
    XCTAssertFalse(any("スーパー").exists)
    reopen()
    shows("運転中 ")
    XCTAssertFalse(app.buttons["前の日"].isEnabled)
    press("行った所の設定")
    press("すべての日の記録を消す")
    app.buttons["消す"].firstMatch.tap()
    XCTAssertTrue(any("運転中 ").waitForNonExistence(timeout: 5))
    reopen()
    shows("今日はまだありません")
    XCTAssertFalse(any("運転").exists)
  }

  /// Deleting one stop leaves the drives, and deleting a day or every day takes them.
  func testSaysThatDrivesAreDeletedToo() throws {
    for (language, menu, title, before, more, delete, one, oneNote, day, dayNote, all, allNote) in [
      (
        "ja", "メニュー", "行った所", "前の日", "行った所の設定", "消す", "この記録を消す", "元に戻せません。", "この日の記録を消す",
        "この日の運転も消えます。元に戻せません。日をまたいだ所は、前後の日からも消えます。", "すべての日の記録を消す",
        "すべての日の運転も消えます。元に戻せません。日をまたいだ所は、前後の日からも消えます。"
      ),
      (
        "en", "Menu", "Where you've been", "Previous day", "Settings for where", "Delete",
        "Delete This Record", "This can't be undone.", "Delete This Day's Records",
        "Drives on this day will be deleted too. This can't be undone. A stay that goes past midnight is deleted from the days on both sides.",
        "Delete the Records of All Days",
        "Drives on all days will be deleted too. This can't be undone. A stay that goes past midnight is deleted from the days on both sides."
      ),
    ] {
      try keepTwoDays()
      begin(language)
      press(language == "ja" ? "ポケット" : "Pocket")
      press(menu)
      press(title)
      press(before)
      press("スーパー")
      press(one)
      confirms(oneNote, "\(language)-delete-stop", with: delete)
      press(more)
      press(day)
      confirms(dayNote, "\(language)-delete-day", with: delete)
      press(more)
      press(all)
      confirms(allNote, "\(language)-delete-all", with: delete)
      app.terminate()
    }
  }
  /// The whole note is compared, so that nothing else is said with it.
  private func confirms(_ note: String, _ name: String, with delete: String) {
    let line = app.staticTexts.matching(NSPredicate(format: "label == %@", note)).firstMatch
    XCTAssertTrue(line.waitForExistence(timeout: 10), note)
    shot(name)
    app.buttons[delete].firstMatch.tap()
    XCTAssertTrue(line.waitForNonExistence(timeout: 10))
  }

  /// Someone with no car still has the days before, and can delete them.
  func testDeletesStopsWithoutDrives() throws {
    try keepTwoDays()
    try FileManager.default.removeItem(at: folder.appending(path: "drives.json"))
    begin()
    press("ポケット")
    press("メニュー")
    press("行った所")
    XCTAssertTrue(app.buttons["前の日"].isEnabled)
    // Today is empty, so only deleting every day does anything.
    press("行った所の設定")
    press("すべての日の記録を消す")
    app.buttons["消す"].firstMatch.tap()
    reopen()
    XCTAssertFalse(app.buttons["前の日"].isEnabled)
  }

  func testEndsTheDriveWhereKeepingIsSwitchedOff() throws {
    try keepTwoDays()
    begin()
    press("ポケット")
    press("メニュー")
    press("行った所")
    shows("運転中 ")
    keepStays(true)
    keepStays(false)
    XCTAssertTrue(any("運転中 ").waitForNonExistence(timeout: 5))
    shows("運転 ")
    reopen()
    shows("いまは残していません")
    // Kept for the tests after this one.
    keepStays(true)
  }

  func testAsksForWhatWaitsForTheCar() throws {
    begin()
    for (said, summary) in [
      ("車を降りたら駐車券", "車を降りた頃に言います"), ("車に乗ったら給油", "車に乗った頃に言います"),
    ] {
      app.textFields.firstMatch.tap()
      app.textFields.firstMatch.typeText(said + "\n")
      shows(summary)
      XCTAssertTrue(app.buttons["頼む"].isEnabled)
      shot("ja-ask-\(summary)")
      press("車とつなぐ")
      shows("まだ届いていません")
      shot("ja-car-none")
      press("閉じる")
      press("やめる")
    }
  }

  /// The app stays closed while Shortcuts runs what an automation of the car would.
  func testShortcutsRecordsADriveAndBringsWhatWaited() throws {
    begin()
    // Notification Center still has what earlier runs brought.
    let number = Int.random(in: 1000...9999), fuel = "給油\(number)", ticket = "駐車券\(number)"
    ask("車に乗ったら\(fuel)")
    ask("車を降りたら\(ticket)")
    app.terminate()

    let notice = notice(fuel)
    run("運転を始めた")
    XCTAssertTrue(hasCome(fuel))
    let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    (shot.name, shot.lifetime) = ("ja-notice", .keepAlways)
    add(shot)
    XCTAssertTrue(notice.waitForNonExistence(timeout: 15))
    XCTAssertNotEqual(app.state, .runningForeground)
    run("運転を始めた")
    XCTAssertFalse(notice.waitForExistence(timeout: 20))
    run("運転を終えた")
    XCTAssertTrue(hasCome(ticket))

    // Opened again with what it kept.
    app.launchEnvironment["PERULA_FILES"] = nil
    begin()
    press("ポケット")
    press("メニュー")
    press("行った所")
    shows("運転 ")
    XCTAssertFalse(any("運転中").exists)
    self.shot("ja-from-shortcuts")
    press("行った所の設定")
    press("車とつなぐ")
    showsSignal("「運転を終えた」")
  }

  /// With keeping off, what waited still comes, and no drive is written down.
  func testShortcutsRecordsNoDriveWhereKeepingIsOff() throws {
    begin()
    let fuel = "給油\(Int.random(in: 1000...9999))"
    ask("車に乗ったら\(fuel)")
    press("ポケット")
    press("メニュー")
    press("行った所")
    keepStays(true)
    keepStays(false)
    app.terminate()

    run("運転を始めた")
    XCTAssertTrue(hasCome(fuel))
    reopen()
    XCTAssertFalse(any("運転").exists)
    press("行った所の設定")
    press("車とつなぐ")
    showsSignal("「運転を始めた」")
    press("閉じる")
    // Kept for the tests after this one.
    keepStays(true)
  }

  /// Makes a shortcut of the one action and runs it.
  private func run(_ action: String) {
    let shortcuts = XCUIApplication(bundleIdentifier: "com.apple.shortcuts")
    shortcuts.launchArguments = ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
    shortcuts.launch()
    let welcome = shortcuts.buttons["続ける"].firstMatch
    if welcome.waitForExistence(timeout: 3) { welcome.tap() }
    let new = shortcuts.buttons["main.button.newshortcut"].firstMatch
    XCTAssertTrue(new.waitForExistence(timeout: 10))
    new.tap()
    let editor = shortcuts.buttons["エディタ"].firstMatch
    if editor.waitForExistence(timeout: 5) { editor.tap() }
    let search = shortcuts.searchFields.firstMatch
    XCTAssertTrue(search.waitForExistence(timeout: 10))
    search.tap()
    search.typeText(action)
    let cell = shortcuts.cells[action].firstMatch
    XCTAssertTrue(cell.waitForExistence(timeout: 10), action)
    cell.tap()
    let play = shortcuts.buttons["再生"].firstMatch
    XCTAssertTrue(play.wait(for: \.isEnabled, toEqual: true, timeout: 10))
    if !play.isHittable { shortcuts.swipeDown() }
    play.tap()
  }

  /// Only what was asked for comes when leaving home, and nothing asks when that was.
  func testLeavingHomeAsksForNoTime() throws {
    try keep(
      "places",
      [["id": "home", "name": "家", "latitude": 35.68, "longitude": 139.76, "inside": true]])
    begin()
    ask("出かける時に傘")
    app.terminate()
    app.launchEnvironment["PERULA_FILES"] = nil
    app.launchArguments += ["-pretend", "家"]
    app.launch()
    XCUIDevice.shared.press(.home)
    XCTAssertTrue(notice("傘").waitForExistence(timeout: 20))
    XCTAssertTrue(notice("傘").waitForNonExistence(timeout: 15))
    XCTAssertFalse(notice("家").waitForExistence(timeout: 5))
  }

  func testComingHomeBringsWhatWaited() throws {
    try keep(
      "places",
      [["id": "home", "name": "家", "latitude": 35.68, "longitude": 139.76, "inside": false]])
    begin()
    ask("帰ったら洗濯")
    ask("出かける時に傘")
    app.terminate()
    app.launchEnvironment["PERULA_FILES"] = nil
    app.launchArguments += ["-pretend", "家"]
    app.launch()
    XCUIDevice.shared.press(.home)
    XCTAssertTrue(notice("洗濯").waitForExistence(timeout: 20))
    XCTAssertFalse(notice("傘").waitForExistence(timeout: 5))
  }

  func testChoosesTheCarAsThePlace() throws {
    begin()
    app.textFields.firstMatch.tap()
    app.textFields.firstMatch.typeText("帰ったら給油\n")
    shows("「家」は、どこですか？")
    press("車")
    shows("車に乗った頃に言います")
    press("出た時")
    shows("車を降りた頃に言います")
    XCTAssertTrue(app.buttons["頼む"].isEnabled)
  }

  func testNoPlaceIsNamedAsTheCar() throws {
    begin()
    press("ポケット")
    press("メニュー")
    press("家や会社の場所")
    press("場所を足す")
    let name = app.textFields.matching(
      NSPredicate(format: "placeholderValue CONTAINS '呼び名'")
    ).firstMatch
    XCTAssertTrue(name.waitForExistence(timeout: 10))
    name.tap()
    name.typeText("車")
    shows("同じ名前の場所があります")
  }
}
