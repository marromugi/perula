import Foundation
import HTTPTypes
import OpenAPIRuntime
import PhoneLog
import Synchronization
import Testing

@testable import Assistant

/// The log as the app uses it: around the server and the calendar of a talk.
final class PhoneLogTests {
  private let server = FakeServer()
  private let calendar = FakeCalendar(.plans([dentist]))
  private let folder = URL.temporaryDirectory.appending(path: "PhoneLogTests-\(UUID())")
  private let clock = Clock()

  private var file: URL { folder.appending(path: "log.jsonl") }

  private static let dentist = Plan(
    title: "歯医者", start: Date(timeIntervalSince1970: 1_797_919_200),
    end: Date(timeIntervalSince1970: 1_797_921_000), isAllDay: false)

  private nonisolated final class Clock: Sendable {
    private let moment = Mutex(Date(timeIntervalSince1970: 1_797_900_000))
    var now: Date { moment.withLock { $0 } }
    func pass(days: Double) { moment.withLock { $0 += days * 24 * 60 * 60 } }
  }

  private nonisolated final class Reports: Sendable {
    private let errors = Mutex<[String]>([])
    var all: [String] { errors.withLock { $0 } }
    func add(_ error: any Error) { errors.withLock { $0.append("\(error)") } }
  }
  private let reports = Reports()

  deinit { try? FileManager.default.removeItem(at: folder) }

  private func log(build: String = "7") -> PhoneLog {
    PhoneLog(
      folder: folder, build: build, now: { [clock] in clock.now },
      report: { [reports] in reports.add($0) })
  }

  private func account(_ log: PhoneLog, token: String? = "secret-token") -> Account {
    Account(
      server: address, transport: WatchedTransport(server, log: log), tokens: FakeTokens(token),
      calendar: WatchedCalendar(calendar, log: log))
  }

  private func ask(_ text: String, _ log: PhoneLog) async throws -> Talk {
    let talk = try #require(account(log).talk)
    talk.send(text)
    try await settled(talk)
    return talk
  }

  private func settled(_ talk: Talk) async throws {
    try await until("every answer to be over") {
      talk.exchanges.allSatisfy { !$0.isWorking } && !talk.isFollowing
    }
  }

  private func written() throws -> String { try String(contentsOf: file, encoding: .utf8) }

  /// Oldest first, in short.
  private func told(_ log: PhoneLog) async throws -> [String] {
    try await log.entries().reversed().map { entry in
      switch entry.event {
      case .asked(let text): "asked \(text)"
      case .calendarRead(_, _, .denied, _): "calendar denied"
      case .calendarRead(_, _, .plans(let plans), _):
        "calendar \(plans.map(\.title).joined(separator: ","))"
      case .answer(let answer): "\(answer.state) \(answer.text)"
      case .conversationRead(let count, let question, let answer):
        "conversation \(count) \(question ?? "-") \(answer?.text ?? "-")"
      case .conversationDeleted: "deleted"
      case .requestStarted(let operation, let isRetry):
        "\(isRetry ? "retry" : "start") \(operation)"
      case .requestEnded(let operation, let end, _): "\(name(of: end)) \(operation)"
      case .signIn: "sign-in"
      case .bookCompared(let cards, let differences, _): "book \(cards) \(differences)"
      case .bookFailed(let error): "book failed \(error.domain)"
      }
    }
  }

  private func name(of end: Event.RequestEnd) -> String {
    switch end {
    case .status(let code): "\(code)"
    case .unreached(let error): "unreached \(error.code)"
    case .broken(let error): "broken \(error.code)"
    case .unreadable: "unreadable"
    case .stopped: "stopped"
    case .unfinished: "unfinished"
    }
  }

  // MARK: - What is kept

  @Test func keepsHowTheBookCompared() async throws {
    let log = log()
    log.bookCompared(cards: 3, differences: ["kept.shelf": 2], seconds: 0.5)
    log.bookFailed(CocoaError(.fileReadNoPermission))
    #expect(
      try await told(log) == [
        "book 3 [\"kept.shelf\": 2]", "book failed \(CocoaError.errorDomain)",
      ])
  }

  @Test func keepsAQuestionToItsAnswer() async throws {
    await server.line("sendMessage", .events([Said.working, Said.waiting]))
    await server.line("replyToPhoneRequest", .events([Said.half, Said.answered]))
    let log = log()
    let talk = try await ask("今日の予定は？", log)
    #expect(
      try await told(log) == [
        "asked 今日の予定は？", "start sendMessage", "waitingForPhone ", "200 sendMessage",
        "calendar 歯医者", "start replyToPhoneRequest", "answered 15時に歯医者です。",
        "200 replyToPhoneRequest",
      ])
    #expect(talk.exchanges.map(\.answer) == [.answered(text: "15時に歯医者です。", plans: [Self.dentist])])

    let entries = try await log.entries()
    #expect(entries.allSatisfy { $0.build == "7" && $0.at == clock.now })
    let id = try #require(talk.exchanges.first?.id)
    #expect(entries.filter { $0.message == id }.count == 7)
    let read = entries.compactMap { entry -> [Date]? in
      guard case .calendarRead(let from, let to, .plans(let plans), _) = entry.event else {
        return nil
      }
      return [from, to] + plans.flatMap { [$0.start, $0.end] }
    }
    #expect(
      read == [
        [1_797_865_200, 1_797_951_600, 1_797_919_200, 1_797_921_000].map(
          Date.init(timeIntervalSince1970:))
      ])
    #expect(reports.all.isEmpty)
  }

  @Test func keepsWhatIOSCarries() async throws {
    let log = log()
    log.carried(isRetry: false)
    log.came(.failure(URLError(.timedOut)), after: 300)
    log.carried(isRetry: true)
    log.came(.failure(URLError(.cancelled)), after: 1)
    log.carried(isRetry: true)
    log.came(.success(200), after: 4)
    #expect(
      try await told(log) == [
        "start readForNotebook", "unreached \(URLError.Code.timedOut.rawValue) readForNotebook",
        "retry readForNotebook", "stopped readForNotebook", "retry readForNotebook",
        "200 readForNotebook",
      ])
    guard case .requestEnded(_, _, 4) = try await log.entries().first?.event else {
      return #expect(Bool(false), "The time it took is kept")
    }
  }

  @Test func tellsHowLongARequestTook() async throws {
    await server.line("sendMessage", .held(.events([Said.answered])))
    let log = log()
    let talk = try #require(account(log).talk)
    talk.send("一")
    try await until("the message") { await server.requests.count == 1 }
    try await Task.sleep(for: .milliseconds(60))
    await server.open()
    try await settled(talk)
    guard case .requestEnded(_, _, let seconds) = try await log.entries().first?.event else {
      return #expect(Bool(false), "The end of the request comes last")
    }
    #expect(seconds >= 0.06 && seconds < 30)
  }

  @Test func saysWhyNothingCame() async throws {
    await server.line("sendMessage", .unreachable, .events([Said.answered]))
    let log = log()
    let talk = try await ask("一", log)
    talk.sendAgain(try #require(talk.exchanges.first?.id))
    try await settled(talk)
    #expect(
      try await told(log) == [
        "asked 一", "start sendMessage", "unreached -1009 sendMessage", "asked 一",
        "retry sendMessage",
        "answered 15時に歯医者です。", "200 sendMessage",
      ])
  }

  @Test func saysWhereAnAnswerBroke() async throws {
    await server.line("sendMessage", .brokenEvents([Said.half]))
    await server.line("sendMessage", .json(404, Said.problem("notFound")))
    let log = log()
    _ = try await ask("一", log)
    #expect(
      try await told(log) == [
        "asked 一", "start sendMessage", "working 15時に", "broken -1005 sendMessage",
        "asked 一", "retry sendMessage", "404 sendMessage",
      ])
  }

  @Test func saysWhenAnAnswerCouldNotBeRead() async throws {
    await server.line("sendMessage", .events([#"{"state":"new"}"#]))
    let log = log()
    _ = try await ask("一", log)
    #expect(try await told(log) == ["asked 一", "start sendMessage", "unreadable sendMessage"])
  }

  @Test func keepsAnAnswerThatWasFollowed() async throws {
    let id = UUID()
    let read = FakeServer.Response.json(200, Said.conversation((id, "一", Said.half)))
    await server.line("readConversation", read)
    await server.line("followAnswer", .events([Said.answered]))
    let log = log()
    let talk = try #require(account(log).talk)
    await talk.load()
    try await settled(talk)
    let entries = try await log.entries()
    let answers = entries.compactMap { entry -> [LoggedPlan]? in
      guard case .answer(let answer) = entry.event else { return nil }
      return answer.plans
    }
    #expect(answers.map { $0.map(\.title) } == [["歯医者"]])
    // The conversation is logged with the message that is newest in it.
    #expect(entries.filter { $0.message == id }.count == 4)
  }

  @Test func keepsPlansInTheOrderTheyStart() async throws {
    let day = Plan(
      title: "旅行", start: clock.now, end: clock.now.addingTimeInterval(86400), isAllDay: true)
    let log = log()
    let slow = SlowCalendar(plans: [Self.dentist, day]) {}
    _ = await WatchedCalendar(slow, log: log).plans(from: clock.now, to: clock.now)
    guard
      case .calendarRead(_, _, .plans(let plans), let seconds) = try await log.entries()[0].event
    else { return #expect(Bool(false), "The calendar was read") }
    #expect(plans.map(\.title) == ["旅行", "歯医者"] && plans.map(\.isAllDay) == [true, false])
    #expect(seconds >= 0.03)
  }

  @Test func isPutAroundTheAppsOwnConnection() async throws {
    await server.line("readConversation", .json(200, Said.conversation()))
    let log = log()
    let account = Account(
      server: address, tokens: FakeTokens("token"), calendar: calendar,
      watching: { [server] _ in WatchedTransport(server, log: log) })
    await account.talk?.load()
    #expect(try await told(log).contains("200 readConversation"))
  }

  #if canImport(Darwin)
    // On Linux the tests run as root, which can write to any file.
    @Test func showsAlsoWhatIsNotWrittenYet() async throws {
      let log = log()
      log.signInEnded(.done)
      try FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: file.path())
      log.signInEnded(.canceled)
      #expect(try await log.entries().map(\.event) == [.signIn(.canceled), .signIn(.done)])
      #expect(!reports.all.isEmpty)
    }
  #endif

  @Test func saysWhenTheResponseWasOfAnotherKind() async throws {
    await server.line("sendMessage", .json(200, "{}"))
    let log = log()
    _ = try await ask("一", log)
    #expect(try await told(log) == ["asked 一", "start sendMessage", "unreadable sendMessage"])
    guard case .requestEnded(_, .unreadable(let error), _) = try await log.entries()[0].event else {
      return #expect(Bool(false), "The request ended")
    }
    #expect(error.domain == "Content-Type" && error.words == "application/json")
  }

  @Test func tellsTheTriesOfOneMessageFromThoseOfAnother() async throws {
    await server.line("sendMessage", .unreachable, .events([Said.answered]))
    let log = log()
    let talk = try await ask("一", log)
    talk.send("二")
    try await settled(talk)
    #expect(try await told(log).filter { $0.hasSuffix("t sendMessage") }.count == 2)
    #expect(try await !told(log).contains("retry sendMessage"))
  }

  @Test func saysWhenAnAnswerEndedHalfway() async throws {
    await server.line("sendMessage", .events([Said.half]), .events([Said.answered]))
    let log = log()
    _ = try await ask("一", log)
    #expect(
      try await told(log) == [
        "asked 一", "start sendMessage", "working 15時に", "unfinished sendMessage", "asked 一",
        "retry sendMessage", "answered 15時に歯医者です。", "200 sendMessage",
      ])
  }

  @Test func saysWhenTheAppStoppedListening() async throws {
    await server.line("sendMessage", .held(.events([Said.answered])))
    await server.line("deleteConversation", .json(204, ""))
    let log = log()
    let talk = try #require(account(log).talk)
    talk.send("一")
    try await until("the message") { await server.requests.count == 1 }
    let deleting = Task { try await talk.deleteAll() }
    try await until("the stop") { talk.isDeleting }
    await server.open()
    try await deleting.value
    #expect(try await told(log).contains("stopped sendMessage"))
  }

  #if canImport(Darwin)
    @Test func staysOutOfBackups() throws {
      log().signInEnded(.done)
      let values = try folder.resourceValues(forKeys: [.isExcludedFromBackupKey])
      #expect(values.isExcludedFromBackup == true)
    }
  #endif

  @Test func saysWhenTheCalendarIsClosed() async throws {
    calendar.reading = .denied
    await server.line("sendMessage", .events([Said.waiting]))
    await server.line("replyToPhoneRequest", .events([Said.denied]))
    let log = log()
    _ = try await ask("一", log)
    #expect(try await told(log).contains("calendar denied"))
  }

  @Test func keepsTheNewestAnswerOfAConversationReadAnew() async throws {
    await server.line(
      "readConversation",
      .json(200, Said.conversation((UUID(), "一", Said.unanswered), (UUID(), "二", Said.answered))))
    let log = log()
    await account(log).talk?.load()
    #expect(
      try await told(log) == [
        "start readConversation", "conversation 2 二 15時に歯医者です。", "200 readConversation",
      ])
  }

  @Test func saysWhenTheConversationIsReadAgain() async throws {
    let read = FakeServer.Response.json(200, Said.conversation())
    await server.line("readConversation", .unreachable, read, read)
    let log = log()
    let talk = try #require(account(log).talk)
    await talk.load()
    await talk.load()
    #expect(
      try await told(log).filter { !$0.hasPrefix("conversation") } == [
        "start readConversation", "unreached -1009 readConversation", "retry readConversation",
        "200 readConversation", "start readConversation", "200 readConversation",
      ])
  }

  @Test func tellsAnErrorInWordsOnlyWhereTheyHoldNothingSent() {
    struct Kept: Decodable { let token: String }
    do {
      _ = try JSONDecoder().decode(Kept.self, from: Data("{}".utf8))
    } catch {
      #expect(LoggedError(error).words == "keyNotFound token")
    }
    #expect(LoggedError(URLError(.timedOut)).words?.isEmpty == false)
    struct Read: Decodable { let events: [Int] }
    do {
      _ = try JSONDecoder().decode(Read.self, from: Data(#"{"events":["歯医者"]}"#.utf8))
    } catch {
      #expect(LoggedError(error).words?.hasPrefix("typeMismatch events.") == true)
      #expect(LoggedError(error).words?.contains("歯医者") == false)
    }
    struct Telling: LocalizedError { let errorDescription: String? = "Bearer secret" }
    let telling = LoggedError(Telling())
    #expect(telling.words == nil && !telling.domain.contains("secret"))
  }

  @Test func keepsNoSecretOfASignIn() async throws {
    await server.line("signIn", .json(200, #"{"token":"ours-token"}"#), .unreachable)
    await server.line("readConversation", .json(200, Said.conversation()))
    let log = log()
    let account = account(log, token: nil)
    for _ in 0..<2 {
      do {
        try await account.signIn(identityToken: "apple-token", nonce: "0123456789abcdef")
        log.signInEnded(.done)
      } catch {
        log.signInEnded(.failed(LoggedError(error)))
      }
    }
    await account.talk?.load()
    #expect(try await told(log).filter { $0 == "sign-in" }.count == 2)
    let text = try written()
    #expect(text.contains("signIn") && text.contains("readConversation"))
    for secret in ["token\"", "-token", "0123456789abcdef", "Bearer"] {
      #expect(!text.contains(secret))
    }
  }

  @Test func isStillThereAfterTheAppWasClosed() async throws {
    await server.line("sendMessage", .events([Said.answered]))
    _ = try await ask("一", log())
    let later = log(build: "8")
    #expect(try await told(later).first == "asked 一")
    later.signInEnded(.canceled)
    #expect(try await later.entries().map(\.build) == ["8", "7", "7", "7", "7"])
  }

  @Test func losesOnlyALineThatWasCutShort() async throws {
    let first = log()
    first.signInEnded(.done)
    let handle = try FileHandle(forWritingTo: file)
    try handle.seekToEnd()
    try handle.write(contentsOf: Data("\n{\"id\":\"cut".utf8))
    try handle.close()
    first.signInEnded(.canceled)
    #expect(try await first.entries().map(\.event) == [.signIn(.canceled), .signIn(.done)])
    #expect(!reports.all.isEmpty)
  }

  // MARK: - What goes

  @Test func goesAfterThirtyDays() async throws {
    let log = log()
    log.signInEnded(.done)
    clock.pass(days: 1)
    log.signInEnded(.canceled)
    clock.pass(days: 28.99)
    #expect(try await log.entries().count == 2)
    // Within the hour in which nothing is deleted by itself.
    clock.pass(days: 0.02)
    #expect(try await log.entries().map(\.event) == [.signIn(.canceled)])
    #expect(!(try written().contains("done")))
    clock.pass(days: 1)
    await self.log().deleteOld()
    #expect(try written().isEmpty)
  }

  @Test func goesAfterThirtyDaysAlsoWhenOnlyNewThingsAreAdded() throws {
    let log = log()
    log.signInEnded(.done)
    clock.pass(days: 30.1)
    log.signInEnded(.canceled)
    let text = try written()
    #expect(!text.contains("done") && text.contains("canceled"))
  }

  @Test func goesWhenThePersonDeletesTheLog() async throws {
    let log = log()
    try await log.deleteAll()
    log.signInEnded(.done)
    try await log.deleteAll()
    #expect(try await log.entries().isEmpty)
    #expect(!FileManager.default.fileExists(atPath: file.path()))
  }

  @Test func losesTheConversationWhenItIsDeleted() async throws {
    await server.line("sendMessage", .events([Said.waiting]))
    await server.line("replyToPhoneRequest", .events([Said.answered]))
    await server.line(
      "readConversation", .json(200, Said.conversation((UUID(), "昔", Said.answered))))
    await server.line("deleteConversation", .json(500, "{}"), .json(204, ""))
    let log = log()
    let talk = try await ask("今日の予定は？", log)
    await talk.load()
    await #expect(throws: (any Error).self) { try await talk.deleteAll() }
    try await talk.deleteAll()
    let text = try written()
    for said in ["今日", "歯医者", "昔", "15時"] { #expect(!text.contains(said)) }
    #expect(
      try await told(log) == [
        "start sendMessage", "200 sendMessage", "start replyToPhoneRequest",
        "200 replyToPhoneRequest", "start readConversation", "200 readConversation",
        "start deleteConversation", "500 deleteConversation", "retry deleteConversation",
        "deleted", "204 deleteConversation",
      ])
  }

  @Test func losesTheConversationAlsoWhenWordOfItsDeletionWasLost() async throws {
    let old = FakeServer.Response.json(200, Said.conversation((UUID(), "昔", Said.answered)))
    await server.line(
      "sendMessage", .events([Said.answered]), .events([Said.half, Said.unanswered]))
    await server.line("deleteConversation", .held(.unreachable), .json(204, ""))
    await server.line("readConversation", old, old, old)
    let log = log()
    let transport = WatchedTransport(server, log: log)
    let account = Account(
      server: address, transport: transport, tokens: FakeTokens("token"), calendar: calendar)
    let talk = try #require(account.talk)
    talk.send("今日の予定は？")
    try await settled(talk)
    let deleting = Task { try await talk.deleteAll() }
    try await until("the deletion") { await server.operations().last == "deleteConversation" }
    #expect(!(try written().contains("今日")))
    let talking = Server(url: address, transport: transport, token: nil)
    _ = try await talking.conversation()
    #expect(!(try written().contains("昔")))
    await server.open()
    await #expect(throws: (any Error).self) { try await deleting.value }
    _ = try await talking.conversation()
    #expect(!(try written().contains("昔")))
    #expect(try await told(log).filter { $0 == "conversation 1 - -" }.count == 1)

    talk.send("二")
    try await settled(talk)
    let told = try await told(log)
    #expect(told.contains("asked 二") && !told.contains("deleted"))

    try await talking.deleteConversation()
    _ = try await talking.conversation()
    #expect(try written().contains("昔"))
  }

  @Test func keepsNothingOfADeletedConversationThatComesLate() async throws {
    await server.line(
      "readConversation", .held(.json(200, Said.conversation((UUID(), "昔", Said.answered)))))
    await server.line("deleteConversation", .json(204, ""))
    await server.always("readConversation", .json(200, Said.conversation()))
    let log = log()
    let talk = try #require(account(log).talk)
    let loading = Task { await talk.load() }
    try await until("the read") { await server.requests.count == 1 }
    try await talk.deleteAll()
    await server.open()
    await loading.value
    #expect(try await told(log).contains("conversation 0 - -"))
    #expect(!(try written().contains("昔")))
  }

  // MARK: - While the file can't be reached

  @Test func waitsWithWhatCouldNotBeWritten() async throws {
    try Data().write(to: folder)
    let log = log()
    log.signInEnded(.done)
    #expect(!reports.all.isEmpty)
    try FileManager.default.removeItem(at: folder)
    log.signInEnded(.canceled)
    #expect(try written().split(separator: "\n").count == 2)
  }

  /// An answer and a reading of the calendar that end only after the deletion.
  @Test func keepsNothingThatBeganBeforeTheDeletion() async throws {
    await server.line("followAnswer", .held(.events([Said.answered])))
    await server.line("deleteConversation", .json(204, ""), .json(204, ""))
    let log = log()
    let talking = Server(url: address, transport: WatchedTransport(server, log: log), token: nil)
    let following = Task { try await talking.followAnswer(to: UUID()) { _ in } }
    try await until("the follow") { await server.requests.count == 1 }
    try await talking.deleteConversation()
    await server.open()
    try await following.value

    let slow = SlowCalendar(plans: [Self.dentist]) { try? await talking.deleteConversation() }
    _ = await WatchedCalendar(slow, log: log).plans(from: clock.now, to: clock.now)
    let told = try await told(log)
    #expect(told.contains("200 followAnswer") && told.filter { $0 == "deleted" }.count == 2)
    #expect(!(try written().contains("歯医者")))
  }

  private struct SlowCalendar: CalendarReader {
    let plans: [Plan]
    let meanwhile: () async -> Void

    func plans(from: Date, to: Date) async -> CalendarReading {
      await meanwhile()
      try? await Task.sleep(for: .milliseconds(30))
      return .plans(plans)
    }
  }

  @Test func keepsWhatIsReadOnceTheDeletionIsSeenToBeDone() async throws {
    await server.line("deleteConversation", .unreachable)
    await server.line(
      "readConversation", .json(200, Said.conversation()),
      .json(200, Said.conversation((UUID(), "新", Said.answered))))
    let log = log()
    let talk = try #require(account(log).talk)
    await #expect(throws: (any Error).self) { try await talk.deleteAll() }
    await talk.load()
    await talk.load()
    #expect(try await told(log).contains("conversation 1 新 15時に歯医者です。"))
  }

  /// A reading that begins during the deletion and ends after it.
  @Test func keepsNothingReadDuringTheDeletion() async throws {
    let old = FakeServer.Response.json(200, Said.conversation((UUID(), "昔", Said.answered)))
    await server.line("readConversation", .held(old))
    let log = log()
    let reading = Mutex<Task<Void, any Error>?>(nil)
    let transport = Interrupted(server) { [server] in
      let transport = WatchedTransport(server, log: log)
      let read = Task {
        let talking = await Server(url: address, transport: transport, token: nil)
        _ = try await talking.conversation()
      }
      reading.withLock { $0 = read }
      while await server.requests.isEmpty { try await Task.sleep(for: .milliseconds(1)) }
    }
    await server.line("deleteConversation", .json(204, ""))
    try await Server(url: address, transport: WatchedTransport(transport, log: log), token: nil)
      .deleteConversation()
    await server.open()
    try await reading.withLock { $0 }?.value
    #expect(try await told(log).contains("200 readConversation"))
    #expect(!(try written().contains("昔")))
  }

  /// Does something else before it passes a request on.
  private nonisolated struct Interrupted: ClientTransport {
    let server: FakeServer
    let meanwhile: @Sendable () async throws -> Void

    init(_ server: FakeServer, meanwhile: @escaping @Sendable () async throws -> Void) {
      self.server = server
      self.meanwhile = meanwhile
    }

    func send(
      _ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
      try await meanwhile()
      return try await server.send(request, body: body, baseURL: baseURL, operationID: operationID)
    }
  }

  @Test func losesALineCutShortWithTheConversation() async throws {
    await server.line("deleteConversation", .json(204, ""))
    let log = log()
    log.signInEnded(.done)
    let handle = try FileHandle(forWritingTo: file)
    try handle.seekToEnd()
    try handle.write(contentsOf: Data("\n{\"text\":\"今日".utf8))
    try handle.close()
    try await #require(account(log).talk).deleteAll()
    #expect(!(try written().contains("今日")))
  }

  @Test func saysWhenTheLogCouldNotBeDeleted() async throws {
    let log = log()
    log.signInEnded(.done)
    let away = folder.appendingPathExtension("away")
    defer { try? FileManager.default.removeItem(at: away) }
    try FileManager.default.moveItem(at: folder, to: away)
    try Data().write(to: folder)
    await #expect(throws: (any Error).self) { try await log.deleteAll() }
  }

  @Test func triesAgainToDeleteWhatIsOld() async throws {
    let log = log()
    log.signInEnded(.done)
    let away = folder.appendingPathExtension("away")
    defer { try? FileManager.default.removeItem(at: away) }
    try FileManager.default.moveItem(at: folder, to: away)
    try Data().write(to: folder)
    clock.pass(days: 30.1)
    await log.deleteOld()
    try FileManager.default.removeItem(at: folder)
    try FileManager.default.moveItem(at: away, to: folder)
    log.signInEnded(.canceled)
    #expect(!(try written().contains("done")))
  }

  @Test func losesTheConversationAlsoWhereItWasNotWrittenYet() async throws {
    try Data().write(to: folder)
    await server.line("sendMessage", .events([Said.answered]))
    await server.line("deleteConversation", .json(204, ""))
    let log = log()
    let talk = try await ask("今日の予定は？", log)
    try await talk.deleteAll()
    try FileManager.default.removeItem(at: folder)
    log.signInEnded(.done)
    #expect(try await told(log).contains("start sendMessage"))
    #expect(!(try written().contains("今日")))
  }

  @Test func losesTheRestAlsoWhereItWasNotWrittenYet() async throws {
    try Data().write(to: folder)
    let log = log()
    log.signInEnded(.done)
    clock.pass(days: 31)
    log.signInEnded(.canceled)
    try FileManager.default.removeItem(at: folder)
    #expect(try await log.entries().map(\.event) == [.signIn(.canceled)])
    try await log.deleteAll()
    #expect(try await log.entries().isEmpty)
  }

  @Test(arguments: [true, false])
  func forgetsTheConversationOnceTheFileCanBeReachedAgain(isOpenedFirst: Bool) async throws {
    await server.line("sendMessage", .events([Said.answered]), .events([Said.answered]))
    await server.line("deleteConversation", .json(204, ""))
    let log = log()
    let talk = try await ask("今日の予定は？", log)
    let away = folder.appendingPathExtension("away")
    defer { try? FileManager.default.removeItem(at: away) }
    try FileManager.default.moveItem(at: folder, to: away)
    try Data().write(to: folder)
    try await talk.deleteAll()
    try FileManager.default.removeItem(at: folder)
    try FileManager.default.moveItem(at: away, to: folder)
    #expect(try written().contains("今日"))
    if isOpenedFirst {
      #expect(try await !told(log).contains { $0.contains("今日") })
    } else {
      _ = try await ask("明日の予定は？", log)
      #expect(try await told(log).contains("asked 明日の予定は？"))
    }
    #expect(!(try written().contains("今日")))
  }

  @Test func losesAllWhenTheConversationCannotBeToldFromTheRest() async throws {
    await server.line("sendMessage", .events([Said.answered]))
    await server.line("deleteConversation", .json(204, ""))
    let log = log()
    let talk = try await ask("今日の予定は？", log)
    // Stands in for a file the iPhone won't let be read, as while it is locked.
    try FileManager.default.removeItem(at: file)
    try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
    try await talk.deleteAll()
    #expect(
      try await told(log) == [
        "start deleteConversation", "deleted", "204 deleteConversation",
      ])
    #expect(try written().contains("deleteConversation"))
  }
}
