import Foundation
import Testing

@testable import Assistant

struct TalkTests {
  private let server = FakeServer()
  private let calendar = FakeCalendar(.plans([dentist]))

  private static let dentist = Plan(
    title: "歯医者", start: Date(timeIntervalSince1970: 1_797_919_200),
    end: Date(timeIntervalSince1970: 1_797_921_000), isAllDay: false)

  private func talk(signedOut: @escaping (Talk) -> Void = { _ in }) -> Talk {
    Talk(
      server: Server(url: address, transport: server, token: "token"), calendar: calendar,
      pause: { _ in try Task.checkCancellation() }, signedOut: signedOut)
  }

  private static let codes = [401: "signedOut", 404: "notFound", 500: "broken"]

  private func refusal(_ status: Int) -> FakeServer.Response {
    .json(status, Said.problem(Self.codes[status] ?? "broken"))
  }

  private func settled(_ talk: Talk) async throws {
    try await until("every answer to be over") {
      talk.exchanges.allSatisfy { !$0.isWorking } && !talk.isFollowing
    }
  }

  @Test func answersFromTheCalendar() async throws {
    await server.line("sendMessage", .events([Said.working, Said.waiting]))
    await server.line("replyToPhoneRequest", .events([Said.half, Said.answered]))
    let talk = talk()
    talk.send(" 今日の予定は？\n")
    #expect(talk.exchanges.map(\.question) == ["今日の予定は？"])
    #expect(talk.exchanges.map(\.answer) == [.working(text: "")])
    try await settled(talk)

    #expect(
      talk.exchanges.map(\.answer) == [.answered(text: "15時に歯医者です。", plans: [Self.dentist])])
    let requests = await server.requests
    #expect(requests.map(\.operation) == ["sendMessage", "replyToPhoneRequest"])
    #expect(requests.allSatisfy { $0.authorization == "Bearer token" })
    let id = try #require(talk.exchanges.first?.id.uuidString.lowercased())
    #expect(requests[1].path == "/v1/messages/\(id)/phone-requests/7/reply")
    #expect(requests[1].body.contains("歯医者"))
    let midnight = Date(timeIntervalSince1970: 1_797_865_200)
    #expect(calendar.asked == [midnight...midnight.addingTimeInterval(24 * 60 * 60)])
    let message = try JSONDecoder().decode([String: String].self, from: Data(requests[0].body.utf8))
    #expect(
      message == ["id": id, "text": "今日の予定は？", "timeZone": TimeZone.current.identifier])
  }

  @Test func readsTheCalendarAsOftenAsItIsAsked() async throws {
    await server.line("sendMessage", .events([Said.waiting]))
    await server.line(
      "replyToPhoneRequest", .events([Said.waiting(for: "8")]), .events([Said.answered]))
    let talk = talk()
    talk.send("今週は？")
    try await settled(talk)
    #expect(calendar.asked.count == 2)
    #expect(await server.requests.last?.path.hasSuffix("/phone-requests/8/reply") == true)
  }

  @Test func saysWhenTheCalendarIsClosed() async throws {
    calendar.reading = .denied
    await server.line("sendMessage", .events([Said.waiting]))
    await server.line("replyToPhoneRequest", .events([Said.denied]))
    let talk = talk()
    talk.send("今日の予定は？")
    try await settled(talk)
    #expect(talk.exchanges.map(\.answer) == [.calendarDenied])
    #expect(await server.requests.last?.body.contains(#""access" : "denied""#) == true)
  }

  @Test func keepsWhatCouldNotBeSentAndSendsItAgainAsTheSameMessage() async throws {
    await server.line("sendMessage", .unreachable, .events([Said.answered]))
    let talk = talk()
    talk.send("今日の予定は？")
    try await settled(talk)
    #expect(talk.exchanges.map(\.answer) == [.unreached])
    #expect(await server.requests.count == 1)

    let id = try #require(talk.exchanges.first?.id)
    talk.sendAgain(id)
    try await settled(talk)
    #expect(talk.exchanges.map(\.id) == [id])
    let requests = await server.requests
    #expect(requests.count == 2 && requests[0].body == requests[1].body)
  }

  @Test func asksAgainAsANewMessageWhenTheAnswerFailed() async throws {
    await server.line("sendMessage", .events([Said.unanswered]), .events([Said.answered]))
    let talk = talk()
    talk.send("今日の予定は？")
    try await settled(talk)
    #expect(talk.exchanges.map(\.answer) == [.unanswered])
    let failed = try #require(talk.exchanges.first?.id)
    talk.sendAgain(failed)
    try await settled(talk)
    #expect(talk.exchanges.map(\.question) == ["今日の予定は？"])
    #expect(talk.exchanges.first?.id != failed)
  }

  @Test(arguments: [true, false])
  func keepsAFailedTryAwayWhenItsRetryDidNotArrive(isRefused: Bool) async throws {
    let retry = isRefused ? .json(429, Said.problem("dailyLimit")) : FakeServer.Response.unreachable
    await server.line("sendMessage", .events([Said.unanswered]), retry)
    let talk = talk()
    talk.send("今日の予定は？")
    try await settled(talk)
    let failed = try #require(talk.exchanges.first?.id)
    talk.sendAgain(failed)
    try await settled(talk)
    let again = talk.exchanges.map(\.id)
    await server.line(
      "readConversation",
      .json(200, Said.conversation((failed, "今日の予定は？", Said.unanswered))))
    await talk.load()
    #expect(talk.exchanges.map(\.id) == again && again != [failed])
  }

  @Test func leavesTwoUnsentInARowInTheirOrder() async throws {
    await server.line("sendMessage", .events([Said.answered]), .unreachable, .unreachable)
    let talk = talk()
    for text in ["一", "二", "三"] {
      talk.send(text)
      try await settled(talk)
    }
    let first = try #require(talk.exchanges.first?.id)
    await server.line(
      "readConversation", .json(200, Said.conversation((first, "一", Said.answered))))
    await talk.load()
    #expect(talk.exchanges.map(\.question) == ["一", "二", "三"])
  }

  @Test(
    arguments: [
      ("今日の予定は", "今日の予定は\n", "今日の予定は"), ("今日の予定は", "今日\nの予定は", "今日の予定は"),
      ("今日の予定は", "今日\nは", "今日の予定は"), ("a\nb", "a\n\nb", "a\nb"), ("", "\n", ""),
      ("Busy", "Busy?\n", "Busy?"), ("Am I bsuy", "Am I busy\n", "Am I busy"),
      ("ab", "x\ny", nil), ("", "a\nb", nil), ("", "\nabc", nil), ("", "a long line\n", nil),
      ("ab", "a", nil), ("ax\nb", "a\nb", nil), ("今日", "今日の", nil),
    ] as [(String, String, String?)])
  func knowsTheReturnKey(old: String, new: String, text: String?) {
    #expect(Talk.returned(from: old, to: new) == text)
  }

  @Test func showsNoFailedTryThatWasAskedAgain() async {
    let (again, alone) = (UUID(), UUID())
    await server.line(
      "readConversation",
      .json(
        200,
        Said.conversation(
          (UUID(), "今日の予定は？", Said.unanswered), (alone, "明日は？", Said.unanswered),
          (again, "今日の予定は？", Said.answered))))
    let talk = talk()
    await talk.load()
    #expect(talk.exchanges.map(\.id) == [alone, again])
  }

  @Test func goesOnAfterTheConnectionBreaks() async throws {
    await server.line(
      "sendMessage", .brokenEvents([Said.working]), .events([Said.half]), .events([Said.answered]))
    let talk = talk()
    talk.send("今日の予定は？")
    try await settled(talk)
    #expect(await server.requests.count == 3)
    #expect(talk.exchanges.first?.answer != .unreached)
  }

  @Test func givesUpWhenTheConnectionKeepsBreaking() async throws {
    for _ in 0..<9 { await server.line("sendMessage", .brokenEvents([Said.working])) }
    let talk = talk()
    talk.send("今日の予定は？")
    try await settled(talk)
    #expect(talk.exchanges.map(\.answer) == [.unreached])
    #expect(await server.requests.count == 4)
  }

  @Test func saysWhenTheDayIsUsedUp() async throws {
    await server.line("sendMessage", .json(429, Said.problem("dailyLimit")))
    let talk = talk()
    talk.send("今日の予定は？")
    try await settled(talk)
    #expect(talk.exchanges.map(\.answer) == [.dailyLimit])
  }

  @Test func signsOutWhenTheServerNoLongerKnowsThePerson() async throws {
    await server.line("sendMessage", .json(401, Said.problem("signedOut")))
    var isSignedOut = false
    let talk = talk { _ in isSignedOut = true }
    talk.send("今日の予定は？")
    try await until("the sign-out") { isSignedOut }
  }

  @Test func sendsNothingEmptyOrTooLong() async {
    let talk = talk()
    #expect(!talk.canSend(" \n"))
    #expect(talk.canSend(String(repeating: "あ", count: 2000)))
    #expect(!talk.canSend(String(repeating: "あ", count: 2001)))
    #expect(!talk.canSend(String(repeating: "😀", count: 1001)))
    talk.send(" ")
    #expect(talk.exchanges.isEmpty)
  }

  @Test func takesUpAnUnfinishedAnswerWhenOpenedAgain() async throws {
    let done = UUID()
    let open = UUID()
    await server.line(
      "readConversation",
      .json(
        200,
        Said.conversation(
          (done, "明日は？", Said.answered), (open, "今日の予定は？", Said.waiting))))
    await server.line("followAnswer", .events([Said.waiting]))
    await server.line("replyToPhoneRequest", .events([Said.answered]))
    let talk = talk()
    await talk.load()
    #expect(talk.exchanges.map(\.id) == [done, open])
    try await settled(talk)
    #expect(talk.exchanges[1].answer == talk.exchanges[0].answer)
    #expect(
      await server.operations() == ["readConversation", "followAnswer", "replyToPhoneRequest"])
  }

  @Test func readsTheConversationUntilItCan() async {
    await server.line(
      "readConversation", .unreachable, .json(500, Said.problem("broken")),
      .json(200, Said.conversation((UUID(), "明日は？", Said.answered))))
    let talk = talk()
    await talk.load()
    #expect(talk.exchanges.count == 1 && talk.isLoaded)
  }

  @Test func keepsWhatTheServerNeverGotWhenReadingAgain() async throws {
    await server.line("sendMessage", .unreachable)
    await server.line(
      "readConversation", .json(200, Said.conversation((UUID(), "明日は？", Said.answered))))
    let talk = talk()
    talk.send("今日の予定は？")
    try await settled(talk)
    await talk.load()
    #expect(talk.exchanges.map(\.question) == ["明日は？", "今日の予定は？"])
    #expect(talk.exchanges.last?.answer == .unreached)
  }

  @Test func goesOnWithAnUnfinishedAnswerAfterABreak() async throws {
    let id = UUID()
    await server.line(
      "readConversation", .json(200, Said.conversation((id, "今日の予定は？", Said.working))))
    await server.line("followAnswer", .unreachable, .events([Said.answered]))
    let talk = talk()
    await talk.load()
    try await settled(talk)
    #expect(talk.exchanges.first?.answer == .answered(text: "15時に歯医者です。", plans: [Self.dentist]))
  }

  @Test func takesTheFinishedAnswerOverADeadConnection() async throws {
    await server.line("sendMessage", .held(.unreachable))
    let talk = talk()
    talk.send("今日の予定は？")
    try await until("the message") { await server.requests.count == 1 }
    let id = try #require(talk.exchanges.first?.id)
    await server.line(
      "readConversation", .json(200, Said.conversation((id, "今日の予定は？", Said.answered))))
    await talk.load()
    let answer = Exchange.Answer.answered(text: "15時に歯医者です。", plans: [Self.dentist])
    #expect(talk.exchanges.map(\.answer) == [answer])
    await server.open()
    try await Task.sleep(for: .milliseconds(50))
    #expect(talk.exchanges.map(\.answer) == [answer])
  }

  @Test(arguments: [true, false]) func leavesWhatWasNotSentWhereItStood(isFirst: Bool) async throws
  {
    let refused = FakeServer.Response.json(429, Said.problem("dailyLimit"))
    let answered = FakeServer.Response.events([Said.answered])
    await server.line("sendMessage", isFirst ? refused : answered, isFirst ? answered : refused)
    await server.line("sendMessage", answered)
    let talk = talk()
    for text in ["一", "二", "三"] {
      talk.send(text)
      try await settled(talk)
    }
    let known = talk.exchanges.filter { $0.answer != .dailyLimit }
    try #require(known.count == 2)
    await server.line(
      "readConversation",
      .json(
        200,
        Said.conversation(
          (known[0].id, known[0].question ?? "", Said.answered),
          (known[1].id, known[1].question ?? "", Said.answered))))
    await talk.load()
    #expect(talk.exchanges.map(\.question) == ["一", "二", "三"])
  }

  /// Where in an answer the server refuses: the message, the reply about the calendar, or the answer read again.
  enum Moment: CaseIterable { case sending, replying, following }

  private func refuse(_ status: Int, when moment: Moment, _ talk: Talk) async {
    switch moment {
    case .sending:
      await server.line("sendMessage", refusal(status))
      talk.send("今日の予定は？")
    case .replying:
      await server.line("sendMessage", .events([Said.waiting]))
      for _ in 0..<4 { await server.line("replyToPhoneRequest", refusal(status)) }
      talk.send("今日の予定は？")
    case .following:
      await server.line(
        "readConversation",
        .json(200, Said.conversation((UUID(), "今日の予定は？", Said.working))))
      for _ in 0..<4 { await server.line("followAnswer", refusal(status)) }
      await talk.load()
    }
  }

  @Test(arguments: Moment.allCases) func signsOutWhereverItIsRefused(moment: Moment) async throws {
    var isSignedOut = false
    let talk = talk { _ in isSignedOut = true }
    await refuse(401, when: moment, talk)
    try await until("the sign-out") { isSignedOut }
  }

  @Test(arguments: Moment.allCases) func dropsAMessageThatIsGone(moment: Moment) async throws {
    let talk = talk()
    await refuse(404, when: moment, talk)
    try await settled(talk)
    #expect(talk.exchanges.isEmpty)
  }

  @Test(arguments: Moment.allCases) func offersToSendAgainWhenTheServerFails(moment: Moment)
    async throws
  {
    let talk = talk()
    await refuse(500, when: moment, talk)
    try await settled(talk)
    #expect(talk.exchanges.map(\.answer) == [.unreached])
  }

  @Test func waitsLongerEachTimeTheConversationCannotBeRead() async {
    var pauses: [Duration] = []
    let talk = Talk(
      server: Server(url: address, transport: server, token: "token"), calendar: calendar,
      pause: { pauses.append($0) }, signedOut: { _ in })
    for _ in 0..<6 { await server.line("readConversation", .unreachable) }
    await server.line("readConversation", .json(200, Said.conversation()))
    await talk.load()
    #expect(pauses == [2, 4, 8, 16, 30, 30].map { .seconds($0) })
  }

  @Test func opensOnceTheConversationIsRead() async {
    await server.line("readConversation", .json(200, Said.conversation()))
    let talk = talk()
    await talk.load()
    #expect(talk.isLoaded)
  }

  @Test func waitsASecondBeforeItReconnects() async throws {
    var pauses: [Duration] = []
    let talk = Talk(
      server: Server(url: address, transport: server, token: "token"), calendar: calendar,
      pause: { pauses.append($0) }, signedOut: { _ in })
    await server.line("sendMessage", .brokenEvents([Said.working]), .events([Said.answered]))
    talk.send("今日の予定は？")
    try await settled(talk)
    #expect(pauses == [.seconds(1)])
  }

  @Test func doesNotSendAgainWhatTheDayHasNoRoomFor() async throws {
    await server.line("sendMessage", .json(429, Said.problem("dailyLimit")))
    let talk = talk()
    talk.send("今日の予定は？")
    try await settled(talk)
    talk.sendAgain(try #require(talk.exchanges.first?.id))
    try await settled(talk)
    #expect(await server.requests.count == 1)
  }

  @Test func opensAlsoWhenTheConversationCannotBeRead() async {
    await server.line("readConversation", .unreachable)
    let talk = Talk(
      server: Server(url: address, transport: server, token: "token"), calendar: calendar,
      pause: { _ in throw CancellationError() }, signedOut: { _ in })
    #expect(!talk.isLoaded)
    await talk.load()
    #expect(talk.isLoaded)
  }

  @Test func showsOnceWhatArrivedThoughItsAnswerWasLost() async throws {
    await server.line("sendMessage", .unreachable)
    let talk = talk()
    talk.send("今日の予定は？")
    try await settled(talk)
    let id = try #require(talk.exchanges.first?.id)
    await server.line(
      "readConversation", .json(200, Said.conversation((id, "今日の予定は？", Said.answered))))
    await talk.load()
    #expect(talk.exchanges.map(\.id) == [id])
    #expect(talk.exchanges.first?.answer != .unreached)
  }

  @Test func keepsAMessageThatIsStillOnItsWay() async throws {
    await server.line("sendMessage", .held(.events([Said.answered])))
    await server.line("readConversation", .json(200, Said.conversation()))
    let talk = talk()
    talk.send("今日の予定は？")
    try await until("the message") { await server.requests.count == 1 }
    await talk.load()
    #expect(talk.exchanges.map(\.question) == ["今日の予定は？"])
    await server.open()
    try await settled(talk)
  }

  @Test func sendsAgainOnlyWhatFailed() async throws {
    await server.line("sendMessage", refusal(500), .held(.events([Said.answered])))
    let talk = talk()
    talk.send("今日の予定は？")
    try await settled(talk)
    let id = try #require(talk.exchanges.first?.id)
    talk.sendAgain(id)
    #expect(talk.exchanges.map(\.answer) == [.working(text: "")])
    await server.open()
    try await settled(talk)
    talk.sendAgain(id)
    #expect(await server.requests.count == 2)
  }

  @Test func dropsWhatTheServerNoLongerHas() async throws {
    await server.line("sendMessage", .events([Said.answered]))
    await server.line("readConversation", .json(200, Said.conversation()))
    let talk = talk()
    talk.send("今日の予定は？")
    try await settled(talk)
    await talk.load()
    #expect(talk.exchanges.isEmpty)
  }

  @Test func readsAgainWhenAMessageWasSentMeanwhile() async throws {
    let id = UUID()
    await server.line(
      "readConversation", .held(.json(200, Said.conversation())),
      .json(200, Said.conversation((id, "読み直したもの", Said.answered))))
    await server.line("sendMessage", .events([Said.answered]))
    let talk = talk()
    async let loaded: Void = talk.load()
    try await until("the first read") { await server.requests.count == 1 }
    talk.send("今日の予定は？")
    try await settled(talk)
    await server.open()
    await loaded
    #expect(talk.exchanges.map(\.id) == [id])
  }

  @Test func deletesEverythingAfterStoppingWhatIsOnItsWay() async throws {
    await server.line("sendMessage", .held(.events([Said.answered])))
    await server.line("deleteConversation", .json(204, ""))
    let talk = talk()
    talk.send("今日の予定は？")
    try await until("the message") { await server.requests.count == 1 }
    async let deleted: Void = talk.deleteAll()
    try await until("the deletion to begin") { talk.isDeleting }
    #expect(!talk.canSend("もう一度"))
    #expect(await server.operations() == ["sendMessage"])
    await server.open()
    try await deleted
    #expect(talk.exchanges.isEmpty && !talk.isDeleting)
    #expect(await server.operations() == ["sendMessage", "deleteConversation"])
  }

  @Test func keepsTheConversationWhenItCouldNotBeDeleted() async throws {
    await server.line("sendMessage", .events([Said.answered]))
    await server.line("deleteConversation", .unreachable, refusal(500))
    let talk = talk()
    talk.send("今日の予定は？")
    try await settled(talk)
    for _ in 0..<2 {
      await #expect(throws: (any Error).self) { try await talk.deleteAll() }
    }
    #expect(talk.exchanges.count == 1 && !talk.isDeleting)
  }

  @Test func signsOutWhenTheDeletionIsRefused() async throws {
    await server.line("deleteConversation", refusal(401))
    var isSignedOut = false
    try await talk { _ in isSignedOut = true }.deleteAll()
    #expect(isSignedOut)
  }

  @Test func sendsNothingAgainDuringADeletion() async throws {
    await server.line("sendMessage", .unreachable)
    await server.line("deleteConversation", .held(.json(204, "")))
    let talk = talk()
    talk.send("今日の予定は？")
    try await settled(talk)
    let id = try #require(talk.exchanges.first?.id)
    async let deleted: Void = talk.deleteAll()
    try await until("the deletion") { await server.requests.count == 2 }
    talk.sendAgain(id)
    #expect(!talk.isFollowing && talk.exchanges.map(\.answer) == [.unreached])
    await server.open()
    try await deleted
    #expect(await server.operations() == ["sendMessage", "deleteConversation"])
  }

  @Test func goesOnWithAnAnswerWhenTheDeletionFailed() async throws {
    await server.line("sendMessage", .held(.events([Said.answered])), .events([Said.answered]))
    await server.line("deleteConversation", .unreachable)
    let talk = talk()
    talk.send("今日の予定は？")
    try await until("the message") { await server.requests.count == 1 }
    let deleted = Task { try await talk.deleteAll() }
    try await until("the deletion to begin") { talk.isDeleting }
    await server.open()
    await #expect(throws: (any Error).self) { try await deleted.value }
    try await settled(talk)
    #expect(talk.exchanges.first?.answer != .unreached)
  }

  @Test func showsNothingReadDuringADeletion() async throws {
    let old = Said.conversation((UUID(), "明日は？", Said.answered))
    await server.line("deleteConversation", .held(.json(204, "")))
    await server.line("readConversation", .held(.json(200, old)))
    // Read as often as it takes until the deletion is over.
    await server.always("readConversation", .json(200, Said.conversation()))
    let talk = talk()
    async let deleted: Void = talk.deleteAll()
    try await until("the deletion") { await server.requests.count == 1 }
    async let loaded: Void = talk.load()
    try await until("the read") { await server.requests.count == 2 }
    await server.open()
    try await deleted
    await loaded
    #expect(talk.exchanges.isEmpty)
  }

  @Test func showsNothingReadBeforeADeletion() async throws {
    await server.line(
      "readConversation",
      .held(.json(200, Said.conversation((UUID(), "明日は？", Said.answered)))),
      .json(200, Said.conversation()))
    await server.line("deleteConversation", .json(204, ""))
    let talk = talk()
    async let loaded: Void = talk.load()
    try await until("the read") { await server.requests.count == 1 }
    try await talk.deleteAll()
    await server.open()
    await loaded
    #expect(talk.exchanges.isEmpty)
  }
}
