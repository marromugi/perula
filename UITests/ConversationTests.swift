import EventKit
import XCTest

@MainActor
final class ConversationTests: XCTestCase {
  private let app = XCUIApplication()
  private var server: StubServer { started ?? { preconditionFailure("setUp starts it") }() }
  private var started: StubServer?

  override func setUp() async throws {
    continueAfterFailure = false
    started = try StubServer()
    app.resetAuthorizationStatus(for: .calendar)
    app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    app.launchEnvironment = ["PERULA_SERVER": await server.start(), "PERULA_TOKEN": "token"]
  }

  override func tearDown() async throws {
    app.terminate()
    server.stop()
  }

  func testAnswersFromTheCalendar() throws {
    let title = "Dentist \(UUID().uuidString.prefix(4))"
    try putOnCalendar(title)
    app.launch()
    expect(app.staticTexts["What should I look up?"])
    keep("empty")
    app.buttons["What's on today?"].tap()
    answerPermission(allow: true)
    expect(app.staticTexts["Looking at your calendar"])
    keep("looking")
    expect(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", title)).firstMatch)
    keep("answered")
    let reply = try XCTUnwrap(server.replies.first)
    let written = try XCTUnwrap(JSONSerialization.jsonObject(with: reply) as? [String: Any])
    let events = try XCTUnwrap(written["events"] as? [[String: Any]])
    let sent = try XCTUnwrap(events.first { $0["title"] as? String == title })
    XCTAssertEqual(Set(sent.keys), ["title", "start", "end", "isAllDay"])
  }

  func testSaysHowToOpenTheCalendar() {
    app.launch()
    app.buttons["What's on today?"].tap()
    answerPermission(allow: false)
    expect(app.buttons["Open Settings"])
    keep("denied")
    XCTAssertEqual(server.replies.count, 1)
  }

  func testKeepsWhatCouldNotBeSent() {
    app.launch()
    expect(app.staticTexts["What should I look up?"])
    server.mood = .silent
    ask("Am I busy today?")
    expect(app.buttons["Send again"])
    expect(app.staticTexts["Am I busy today?"])
    keep("unreached")
    server.mood = .answering
    app.buttons["Send again"].tap()
    answerPermission(allow: true)
    expect(app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH 'Today:'")).firstMatch)
  }

  func testSaysWhenTheDayIsUsedUp() {
    server.mood = .usedUp
    app.launch()
    expect(app.staticTexts["What should I look up?"])
    let field = app.textFields["Ask about your plans"].firstMatch
    field.tap()
    field.typeText("\n")
    field.typeText("Busy?\n")
    expect(app.staticTexts["Busy?"])
    expect(app.staticTexts["That's all for today. You can ask again after midnight."])
    XCTAssertEqual(server.requests.filter { $0 == "POST /v1/messages" }.count, 1)
    keep("limit")
  }

  func testDeletesTheConversationOnlyAfterAYes() {
    server.mood = .usedUp
    app.launch()
    app.buttons["What's on today?"].tap()
    expect(app.staticTexts["That's all for today. You can ask again after midnight."])
    openDeletion()
    keep("deleting")
    app.alerts.buttons["Cancel"].tap()
    XCTAssertFalse(server.requests.contains("DELETE /v1/conversation"))
    openDeletion()
    app.alerts.buttons["Delete"].tap()
    expect(app.staticTexts["What should I look up?"])
    XCTAssertTrue(server.requests.contains("DELETE /v1/conversation"))
  }

  func testSendsNothingBeforeSignIn() {
    app.launchEnvironment["PERULA_TOKEN"] = nil
    app.launch()
    expect(app.staticTexts["Everyday things, left to perula."])
    // What the person agrees to, word for word as it was agreed.
    for text in [
      "Your words, and only the plans an answer needs",
      "perula's server (Cloudflare), and Claude, an AI by Anthropic. Words to look up on the web also go to a search service (Tavily)",
      "Your conversations. Delete them all any time",
      "By continuing, you agree to the above being sent.",
    ] {
      let words = NSPredicate(format: "label CONTAINS %@", text)
      expect(app.descendants(matching: .any).matching(words).firstMatch)
    }
    keep("sign-in")
    app.tabBars.buttons["Places"].tap()
    expect(app.staticTexts["No Places Yet"])
    XCTAssertTrue(server.requests.isEmpty)
  }

  func testKeepsALogOfAQuestion() throws {
    let title = "Dentist \(UUID().uuidString.prefix(4))"
    try putOnCalendar(title)
    app.launch()
    app.buttons["What's on today?"].tap()
    answerPermission(allow: true)
    expect(app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH 'Today:'")).firstMatch)
    openLog("View Log")
    for text in [
      "Answer (answered): Today:", "Request ended: replyToPhoneRequest, HTTP 200", "Calendar: ",
      "Request started: sendMessage", "Sent: What's on today?",
    ] { expect(line(text)) }
    keep("log")
    line("Calendar: ").tap()
    expect(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", title)).firstMatch)
    expect(
      line(Date.now.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day())))
    keep("log-calendar")
    app.navigationBars.buttons.firstMatch.tap()

    app.buttons["Share"].tap()
    let warning = "The log contains your conversations and plans. Check who you send it to."
    expect(app.alerts.staticTexts[warning])
    keep("log-share-warning")
    app.alerts.buttons["Share"].tap()
    expect(app.otherElements["ActivityListView"].firstMatch)
    // It slides in after it is there.
    Thread.sleep(forTimeInterval: 1.5)
    keep("log-share")
    app.terminate()

    app.launch()
    openLog("View Log")
    expect(line("Request ended: readConversation"))
    app.buttons["Delete Log"].tap()
    expect(app.staticTexts["Nothing logged yet"])
    keep("log-empty")
  }

  func testLosesTheConversationFromTheLogWhenItIsDeleted() {
    app.launch()
    app.buttons["What's on today?"].tap()
    answerPermission(allow: false)
    expect(app.buttons["Open Settings"])
    openDeletion()
    app.alerts.buttons["Delete"].tap()
    expect(app.staticTexts["What should I look up?"])
    openLog("View Log")
    expect(line("Conversations deleted"))
    expect(line("Request started: sendMessage"))
    XCTAssertFalse(line("Sent: ").exists || line("Calendar: ").exists || line("Answer ").exists)
    keep("log-after-deletion")
  }

  func testLogsWhyNothingCame() {
    app.launch()
    expect(app.staticTexts["What should I look up?"])
    server.mood = .silent
    ask("Am I busy today?")
    expect(app.buttons["Send again"])
    openLog("View Log")
    expect(line("Request ended: sendMessage, no response (NSURLErrorDomain"))
    keep("log-unreached")
  }

  func testOpensTheLogBeforeSignInInJapanese() {
    app.launchArguments = ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
    app.launchEnvironment["PERULA_TOKEN"] = nil
    app.launch()
    expect(app.staticTexts["身の回りのことを、perula に。"])
    openLog("記録を見る", menu: "メニュー")
    expect(app.staticTexts["記録はまだありません"])
    expect(app.buttons["共有する"])
    expect(app.buttons["記録を消す"])
    keep("log-empty-ja")
  }

  func testSpeaksJapanese() {
    app.launchArguments = ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
    app.launch()
    app.buttons["今日の予定は？"].tap()
    answerPermission(allow: true)
    expect(app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH 'Today:'")).firstMatch)
    keep("answered-ja")
    app.launchEnvironment["PERULA_TOKEN"] = nil
    app.launch()
    expect(app.staticTexts["身の回りのことを、perula に。"])
    keep("sign-in-ja")
  }

  private func ask(_ text: String) {
    let field =
      app.textViews.firstMatch.exists ? app.textViews.firstMatch : app.textFields.firstMatch
    field.tap()
    field.typeText(text)
    // The keyboard has a Send of its own.
    app.buttons["arrow.up"].tap()
  }

  private func openLog(_ name: String, menu: String = "More") {
    app.navigationBars.buttons[menu].tap()
    keep("menu")
    app.buttons[name].tap()
  }

  /// A line of the log that begins like this.
  private func line(_ text: String) -> XCUIElement {
    app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", text)).firstMatch
  }

  private func openDeletion() {
    app.navigationBars.buttons["More"].tap()
    app.buttons["Delete All Conversations"].tap()
    expect(app.alerts.firstMatch)
  }

  /// The system's own question comes from outside the app, in the simulator's language.
  private func answerPermission(allow: Bool) {
    let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    let button = springboard.buttons["kTCCServiceCalendar-\(allow ? "allow" : "deny")-button"]
    expect(button.firstMatch)
    keep("permission")
    button.firstMatch.tap()
  }

  private func putOnCalendar(_ title: String) throws {
    let store = EKEventStore()
    guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else {
      throw XCTSkip("Let the test runner at the calendar first, as README.md says")
    }
    let event = EKEvent(eventStore: store)
    event.title = title
    event.startDate = Calendar.current.startOfDay(for: .now) + 15 * 3600
    event.endDate = event.startDate + 1800
    event.calendar = store.defaultCalendarForNewEvents
    try store.save(event, span: .thisEvent)
  }

  private func expect(_ element: XCUIElement, line: UInt = #line) {
    XCTAssertTrue(element.comes(within: 15), "\(element) never came", line: line)
  }

  private func keep(_ name: String) {
    let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    shot.name = name
    shot.lifetime = .keepAlways
    add(shot)
  }
}
