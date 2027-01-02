import Foundation
import Testing

@testable import Assistant

/// A question answered step by step, with the server's side made up.
struct TurnsTests {
  private let server = FakeServer()
  private final class Work: CardWork {
    var ran: [String] = [], shown: [String] = []
    var refusals: [String] = []
    var told: String?
    var whenRun: () -> Void = {}
    func run(_ code: String) async -> (output: String, isFailed: Bool) {
      ran.append(code)
      whenRun()
      return (told ?? "見つけた \(ran.count)", code == "throw")
    }
    func show(_ pieces: String) async -> String? {
      shown.append(pieces)
      return refusals.isEmpty ? nil : refusals.removeFirst()
    }
  }
  private let work = Work()
  private var reader: SharedReader {
    .init(server: .init(url: address, transport: server, token: "ours")) {}
  }

  private static func words(_ words: String) -> String { #"{"type":"words","words":"\#(words)"}"# }
  private static func run(_ id: String, _ code: String = "return 1") -> String {
    #"{"type":"call","id":"\#(id)","name":"run","input":"{\"code\":\"\#(code)\"}"}"#
  }
  private static func show(_ id: String) -> String {
    #"{"type":"call","id":"\#(id)","name":"show","input":"{\"blocks\":[]}"}"#
  }
  private static func end(_ made: String) -> String { #"{"type":"end","made":"\#(made)"}"# }

  private func answer(_ question: Question = .init(said: "x", about: "全部", overview: "c1"))
    async throws(SharedRefusal) -> String
  {
    var said = ""
    try await reader.answer(question, with: work) { said += $0 }
    return said
  }
  private func bodies() async throws -> [[String: Any]] {
    try await server.requests.map {
      try #require(try JSONSerialization.jsonObject(with: Data($0.body.utf8)) as? [String: Any])
    }
  }

  @Test func readsOutAnAnswerThatNeedsNothing() async throws {
    await server.line("takeTurn", .events([Self.words("金沢"), Self.words("だよ"), Self.end("a")]))
    #expect(try await answer() == "金沢だよ")
    #expect(work.ran.isEmpty && work.shown.isEmpty)
    #expect(await server.requests.count == 1)
  }

  @Test func sendsBackWhatCameOfTheScriptsWithAllBeforeAsItWas() async throws {
    await server.line(
      "takeTurn", .events([Self.run("a"), Self.run("b", "throw"), Self.end("1")]),
      .events([Self.run("c"), Self.end("2")]), .events([Self.words("これ"), Self.end("3")]))
    let question = Question(
      said: "どこ？", about: "全部", overview: "c1", earlier: [(said: "前", answer: "後")], voice: .brief)
    #expect(try await answer(question) == "これ")
    #expect(work.ran == ["return 1", "throw", "return 1"])

    let sent = try await bodies()
    #expect(sent.count == 3 && sent.allSatisfy { $0["hasMemos"] as? Bool == true })
    #expect(sent.allSatisfy { $0["hasTallies"] as? Bool == true })
    #expect(sent.allSatisfy { $0["drawsFound"] as? Bool == true })
    #expect(sent.allSatisfy { $0["keepsForms"] as? Bool == true })
    #expect(sent.allSatisfy { $0["drawsStyles"] as? Bool == true })
    for key in ["id", "askedAt", "overview", "about", "said", "timeZone", "language"] {
      #expect(Set(sent.map { $0[key] as? String ?? "" }).count == 1, "\(key)")
    }
    #expect(sent[0]["id"] as? String == question.id.uuidString.lowercased())
    #expect((sent[0]["steps"] as? [Any])?.isEmpty == true)
    let steps = try #require(sent[2]["steps"] as? [[String: Any]])
    #expect(sent.allSatisfy { ($0["voice"] as? [String: String])?["name"] == "brief" })
    #expect(steps.map { $0["made"] as? String } == ["1", "2"])
    let results = try #require(steps[0]["results"] as? [[String: Any]])
    #expect(results.map { $0["id"] as? String } == ["a", "b"])
    #expect(results.map { $0["output"] as? String } == ["見つけた 1", "見つけた 2"])
    #expect(results.map { $0["failed"] as? Bool } == [false, true])
  }

  @Test func amongOthersTellsWhoIsThereInPlaceOfWhatWasSaidAlone() async throws {
    await server.line("takeTurn", .events([Self.words("海"), Self.end("1")]))
    let heard = (0..<41).map { Question.Company.Heard(who: $0 == 40 ? nil : "ゆき", words: "\($0)") }
    let question = Question(
      said: "@テルラ どこ？", about: "全部", overview: "c1", earlier: [(said: "秘密", answer: "後")],
      name: "テルラ", company: .init(me: "あお", others: ["ゆき"], heard: heard))
    #expect(try await answer(question) == "海")
    let sent = try #require(try await bodies().first)
    #expect(sent["name"] as? String == "テルラ" && (sent["earlier"] as? [Any])?.isEmpty == true)
    let company = try #require(sent["company"] as? [String: Any])
    #expect(company["me"] as? String == "あお" && company["others"] as? [String] == ["ゆき"])
    let told = try #require(company["heard"] as? [[String: String]])
    #expect(told.count == 40 && told.first == ["who": "ゆき", "words": "1"])
    #expect(told.last == ["words": "40"])
  }

  @Test func letsItBeKeptOnlyWhenThePersonDoesAndIsAlone() async throws {
    let company = Question.Company(me: "あお", others: ["ゆき"], heard: [])
    for (mayKeep, company, sent) in [
      (true, nil, true), (false, nil, nil), (true, company, nil),
    ] as [(Bool, Question.Company?, Bool?)] {
      await server.line("takeTurn", .events([Self.words("海"), Self.end("1")]))
      _ = try await answer(
        .init(said: "x", about: "全部", overview: "c1", company: company, mayKeep: mayKeep))
      #expect(try await bodies().last?["mayKeep"] as? Bool == sent)
    }
  }

  @Test func beginsAParagraphForWhatIsSaidAfterALook() async throws {
    await server.line(
      "takeTurn", .events([Self.words("見る"), Self.words("ね"), Self.run("a"), Self.end("1")]),
      .events([Self.run("b"), Self.end("2")]),
      .events([Self.words("あった"), Self.words("よ"), Self.end("3")]))
    #expect(try await answer() == "見るね\nあったよ")
  }

  private static func doing(_ kind: String, _ words: String) -> String {
    #"{"type":"doing","kind":"\#(kind)","words":"\#(words)"}"#
  }

  @Test func tellsWhatIsDoneWhileNoWordsCome() async throws {
    await server.line(
      "takeTurn", .events([Self.doing("sum", "割っているよ"), Self.run("a"), Self.end("1")]),
      .events([Self.run("b"), Self.end("2")]),
      .events([#"{"type":"doing","kind":"lay"}"#, Self.show("c"), Self.end("3")]))
    var told: [Doing] = []
    try await reader.answer(
      .init(said: "x", about: "全部", overview: "c1"), with: work, doing: { told.append($0) }
    ) { _ in }
    #expect(told == [Doing(.sum, "割っているよ"), Doing(.look), Doing(.lay)])
    #expect(try await bodies().allSatisfy { $0["hearsDoing"] as? Bool == true })
  }

  @Test func asksToBeToldNothingWhereNobodyHears() async throws {
    await server.line("takeTurn", .events([Self.words("海"), Self.end("1")]))
    _ = try await answer()
    #expect(try await bodies().allSatisfy { $0["hearsDoing"] == nil })
  }

  @Test func isOverOnceThePiecesAreShown() async throws {
    await server.line("takeTurn", .events([Self.show("a"), Self.end("1")]))
    #expect(try await answer().isEmpty)
    #expect(work.shown == [#"{"blocks":[]}"#])
    #expect(await server.requests.count == 1)
  }

  @Test func tellsClaudeWhyThePiecesCouldNotBeShown() async throws {
    work.refusals = ["無いカード"]
    await server.line(
      "takeTurn", .events([Self.show("a"), Self.end("1")]),
      .events([Self.show("b"), Self.end("2")])
    )
    _ = try await answer()
    let steps = try #require(try await bodies()[1]["steps"] as? [[String: Any]])
    let result = try #require((steps[0]["results"] as? [[String: Any]])?.first)
    #expect(result["output"] as? String == "無いカード" && result["failed"] as? Bool == true)
    #expect(work.shown.count == 2)
  }

  @Test func cutsWhatAScriptToldToWhatTheServerTakes() async throws {
    work.told = String(repeating: "あ", count: 30_000)
    await server.line(
      "takeTurn", .events([Self.run("a"), Self.end("1")]), .events([Self.end("2")]))
    _ = try await answer()
    let steps = try #require(try await bodies()[1]["steps"] as? [[String: Any]])
    let result = try #require((steps[0]["results"] as? [[String: Any]])?.first)
    #expect((result["output"] as? String)?.utf16.count == 20_000)
  }

  /// Nothing is carried out for a step that has no end, or it would be carried out twice.
  @Test(arguments: [true, false])
  func asksOnceMoreForAStepThatBrokeOff(isCut: Bool) async throws {
    let broken = [Self.run("a")]
    await server.line(
      "takeTurn", isCut ? .brokenEvents(broken) : .events(broken),
      .events([Self.words("これ"), Self.end("1")]))
    #expect(try await answer() == "これ")
    #expect(work.ran.isEmpty)
    let sent = try await bodies().map {
      try JSONSerialization.data(withJSONObject: $0, options: .sortedKeys)
    }
    #expect(sent.count == 2 && sent[0] == sent[1])
  }

  @Test func aStepThatCameToItsEndIsWholeThoughTheConnectionBreaks() async throws {
    await server.line(
      "takeTurn", .brokenEvents([Self.words("これ"), Self.run("a"), Self.end("1")]),
      .events([Self.words("だよ"), Self.end("2")]))
    #expect(try await answer() == "これ\nだよ")
    #expect(work.ran == ["return 1"])
    #expect(await server.requests.count == 2)
  }

  @Test func givesUpWhenItBreaksOffAgainOrWasPartlyReadOut() async throws {
    await server.line("takeTurn", .events([]), .unreachable, .events([Self.end("1")]))
    await #expect(throws: SharedRefusal.failed) { try await answer() }
    #expect(await server.requests.count == 2)
    let other = FakeServer(["takeTurn": [.events([Self.words("こ")]), .events([Self.end("1")])]])
    let reader = SharedReader(server: .init(url: address, transport: other, token: "ours")) {}
    await #expect(throws: SharedRefusal.failed) {
      try await reader.answer(.init(said: "x", about: "", overview: ""), with: work) { _ in }
    }
    #expect(await other.requests.count == 1)
  }

  @Test(arguments: [
    (401, "signedOut", SharedRefusal.signedOut), (429, "dailyLimit", .dailyLimit),
    (400, "invalid", .failed), (500, "broken", .failed),
  ])
  func saysWhyThereIsNoAnswer(_ status: Int, _ code: String, _ refusal: SharedRefusal) async throws
  {
    await server.line("takeTurn", .json(status, Said.problem(code)))
    await #expect(throws: refusal) { try await answer() }
    #expect(await server.requests.count == 1)
  }

  @Test func sendsNothingMoreOnceItIsStopped() async throws {
    await server.line("takeTurn", .events([Self.run("a"), Self.run("b"), Self.end("1")]))
    let task = Task { try? await answer() }
    work.whenRun = { task.cancel() }
    _ = await task.value
    #expect(work.ran.count == 1)
    #expect(await server.requests.count == 1)
  }

  @Test func runsNothingOnceItIsStoppedInTheWords() async throws {
    await server.line("takeTurn", .events([Self.words("こ"), Self.run("a"), Self.end("1")]))
    let task = Task {
      try? await reader.answer(.init(said: "x", about: "", overview: ""), with: work) { _ in
        withUnsafeCurrentTask { $0?.cancel() }
      }
    }
    _ = await task.value
    #expect(work.ran.isEmpty)
    #expect(await server.requests.count == 1)
  }

  @Test func tellsThatThePersonIsSignedOut() async throws {
    await server.line("takeTurn", .json(401, Said.problem("signedOut")))
    var count = 0
    let reader = SharedReader(server: .init(url: address, transport: server, token: "ours")) {
      count += 1
    }
    await #expect(throws: SharedRefusal.signedOut) {
      try await reader.answer(.init(said: "x", about: "", overview: ""), with: work) { _ in }
    }
    #expect(count == 1)
  }

  @Test func staysWithinTheServersLimits() async throws {
    let long = String(repeating: "あ", count: 30_000)
    await server.line("takeTurn", .events([Self.end("1")]))
    _ = try? await answer(
      .init(
        said: long, about: long, overview: long,
        earlier: (1...13).map { (said: "\($0) \(long)", answer: long) }))
    let sent = try #require(try await bodies().first)
    let length = { (key: String) in (sent[key] as? String)?.utf16.count }
    #expect(length("said") == 2000 && length("about") == 600 && length("overview") == 20_000)
    let earlier = try #require(sent["earlier"] as? [[String: String]])
    #expect(earlier.count == 12 && earlier.allSatisfy { $0["said"]?.utf16.count == 2000 })
    #expect(earlier.first?["said"]?.hasPrefix("2 ") == true)
    #expect(earlier.last?["said"]?.hasPrefix("13 ") == true)
    #expect(earlier.allSatisfy { $0["answer"]?.utf16.count == 20_000 })
  }
}
