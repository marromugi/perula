import Foundation
import ServerAPI
import Testing

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

@testable import Assistant

/// What leaves the iPhone when Claude is asked about what the person keeps.
struct SendingTests {
  private let server = FakeServer()
  private final class SignOuts { var count = 0 }
  private let signOuts = SignOuts()

  private var reader: SharedReader {
    .init(server: .init(url: address, transport: server, token: "ours")) { [signOuts] in
      signOuts.count += 1
    }
  }
  private func body() async throws -> [String: Any] {
    let request = try #require(await server.requests.last)
    #expect(request.authorization == "Bearer ours")
    return try #require(
      JSONSerialization.jsonObject(with: Data(request.body.utf8)) as? [String: Any])
  }
  private let long = String(repeating: "あ", count: 30_000)
  private func length(_ value: Any?) -> Int? { (value as? String)?.utf16.count }

  @Test func readsWhatWasSharedWithinTheServersLimits() async throws {
    await server.line(
      "readShared",
      .json(200, #"{"kind":"place","name":"店","places":[{"name":"店","area":"青山"}]}"#))
    let thing = SharedThing(
      link: URL(string: "https://example.com/" + String(repeating: "a", count: 2000)), title: long,
      text: long, wordsInPicture: long, note: long)
    let found = try await reader.read(thing)
    #expect(found.kind == .place && found.places == [.named("店", "青山")])
    let sent = try await body()
    #expect(sent["link"] == nil && length(sent["title"]) == 1000 && length(sent["note"]) == 500)
    #expect(length(sent["text"]) == 10_000 && length(sent["wordsInPicture"]) == 10_000)
  }

  @Test(arguments: [(2000, true), (2001, false)])
  func sendsALinkTheServerTakes(length: Int, isSent: Bool) async throws {
    await server.line("readShared", .json(200, #"{"kind":"other","places":[]}"#))
    let start = "https://example.com/"
    let link = start + String(repeating: "a", count: length - start.count)
    _ = try await reader.read(
      SharedThing(link: URL(string: link), title: nil, text: nil, wordsInPicture: nil, note: nil))
    #expect(try await body()["link"] as? String == (isSent ? link : nil))
  }

  @Test func asksForLooksByNameAlone() async throws {
    await server.line(
      "choosePocketLooks",
      .json(200, #"{"looks":[{"icon":"inn","color":"blue"},{"icon":"sea","color":"sky"}]}"#))
    let looks = try await reader.looks(for: ["宿", " ", long])
    #expect(looks.map { $0?.icon } == ["inn", nil, "sea"])
    let sent = try await body()
    #expect(Set(sent.keys) == ["timeZone", "names"])
    #expect((sent["names"] as? [String])?.map(\.utf16.count) == [1, 60])
  }

  @Test func takesAllThatWasFound() async throws {
    await server.line(
      "readShared",
      .json(
        200,
        #"{"kind":"event","name":"市","summary":"川辺の市","places":[],"starts":"2026-12-24","ends":"2026-12-25","hours":"10-18"}"#
      ))
    let found = try await reader.read(
      SharedThing(link: nil, title: "x", text: nil, wordsInPicture: nil, note: nil))
    #expect(
      found
        == SharedFinding(
          kind: .event, name: "市", summary: "川辺の市", places: [], starts: "2026-12-24",
          ends: "2026-12-25", hours: "10-18"))
  }

  @Test(arguments: FieldType.allCases)
  func aFieldKeepsItsTypeOnTheWayThereAndBack(_ type: FieldType) async throws {
    await server.line(
      "readForNotebook",
      .json(
        200,
        #"{"does":"open","notebook":{"name":"本","fields":[{"name":"題","type":"\#(type.rawValue)"}]},"values":[]}"#
      ))
    let book = NotebookShape(name: "本", isMoney: false, fields: [.init(name: "題", type: type)])
    let reading = try await reader.read(
      HandedThing(request: "x", wordsInPicture: nil, picture: nil, notebooks: [book], declined: []))
    guard case .open(book) = reading else {
      Issue.record("\(reading)")
      return
    }
    let books = try #require(try await body()["notebooks"] as? [[String: Any]])
    let field = try #require((books[0]["fields"] as? [[String: Any]])?.first)
    #expect(field["type"] as? String == type.rawValue)
  }

  @Test func sendsOfANotebookItsNameAndFieldsAlone() async throws {
    await server.line("readForNotebook", .json(200, #"{"does":"ask","values":[]}"#))
    let book = NotebookShape(
      name: "会計", isMoney: true,
      fields: (0..<25).map { .init(name: "項目\($0)", type: $0 == 0 ? .money : .text) })
    let handed = HandedThing(
      request: long, wordsInPicture: nil, picture: Data([1, 2]),
      notebooks: Array(repeating: book, count: 60), declined: (0..<60).map(String.init))
    guard case .ask(nil) = try await reader.read(handed) else {
      Issue.record("not an asking")
      return
    }
    let sent = try await body()
    let books = try #require(sent["notebooks"] as? [[String: Any]])
    #expect(books.count == 50 && Set(books[0].keys) == ["name", "template", "fields"])
    #expect((books[0]["fields"] as? [Any])?.count == 20)
    #expect(length(sent["request"]) == 1000 && sent["picture"] as? String == "AQI=")
    #expect((sent["declined"] as? [String])?.first == "10")
  }

  @Test func takesNoWritingWithoutItsNotebook() async throws {
    await server.line("readForNotebook", .json(200, #"{"does":"write","values":[]}"#))
    let handed = HandedThing(
      request: "x", wordsInPicture: nil, picture: nil, notebooks: [], declined: [])
    await #expect(throws: SharedRefusal.failed) { try await reader.read(handed) }
  }

  @Test func sendsNoNotebookTheServerWouldRefuse() async throws {
    await server.line("readForNotebook", .json(200, #"{"does":"ask","values":[]}"#))
    let bare = NotebookShape(name: "空", isMoney: false, fields: [])
    let book = NotebookShape(name: long, isMoney: false, fields: [.init(name: long, type: .text)])
    _ = try await reader.read(
      HandedThing(
        request: "x", wordsInPicture: nil, picture: nil, notebooks: [bare, book], declined: []))
    let books = try #require(try await body()["notebooks"] as? [[String: Any]])
    #expect(books.count == 1 && length(books[0]["name"]) == 60)
    #expect(length((books[0]["fields"] as? [[String: Any]])?.first?["name"]) == 60)
  }

  @Test(arguments: ["write", "propose", "open", "answer", "ask"])
  func takesAReadingAsWhatItIs(_ does: String) async throws {
    await server.line(
      "readForNotebook",
      .json(
        200,
        #"{"does":"\#(does)","words":"2 冊","notebook":{"name":"本","template":"money","fields":[{"name":"題","type":"text"}]},"values":[{"field":"題","value":"春","source":"said"}],"items":[{"name":"米","amount":"2242 JPY"}]}"#
      ))
    let reading = try await reader.read(
      HandedThing(request: "x", wordsInPicture: nil, picture: nil, notebooks: [], declined: []))
    let book = NotebookShape(name: "本", isMoney: true, fields: [.init(name: "題", type: .text)])
    switch reading {
    case .write(book, let values, let items), .propose(book, let values, let items):
      #expect(values.map(\.value) == ["春"] && values[0].source == .said)
      #expect(items.map(\.amount) == ["2242 JPY"])
      if case .write = reading { #expect(does == "write") } else { #expect(does == "propose") }
    case .open(book): #expect(does == "open")
    case .answer("2 冊"): #expect(does == "answer")
    case .ask("2 冊"): #expect(does == "ask")
    default: Issue.record("\(reading) for \(does)")
    }
  }

  private let thing = CollectedThing(
    id: 3, name: "川辺のホール", kind: "式場", group: nil, facts: [("費用", "380 万円から")],
    hasPicture: true, hasPlace: true, hasPage: false)

  @Test func talksOfThingsByNumberAndWithoutPicturesOrPlaces() async throws {
    await server.line(
      "talk",
      .events([
        #"{"type":"words","words":"ここ"}"#, #"{"type":"end","answer":"ここ"}"#,
      ]))
    var steps: [String] = []
    try await reader.talk(
      "どこ？", about: "結婚式", things: Array(repeating: thing, count: 120),
      earlier: (0..<20).map { ("\($0)", "x") }
    ) { step in
      if case .words(let words) = step { steps.append(words) }
      if case .end(let whole) = step { steps.append("end \(whole)") }
    }
    #expect(steps == ["ここ", "end ここ"])
    let sent = try await body()
    let things = try #require(sent["things"] as? [[String: Any]])
    #expect(things.count == 100)
    #expect(
      Set(things[0].keys) == [
        "id", "name", "kind", "facts", "hasPicture", "hasPlace", "hasPage",
      ])
    #expect(things[0]["id"] as? String == "3" && things[0]["hasPicture"] as? Bool == true)
    #expect(things[0]["hasPlace"] as? Bool == true && things[0]["hasPage"] as? Bool == false)
    #expect((sent["earlier"] as? [[String: Any]])?.first?["said"] as? String == "8")
    #expect(sent["canPress"] as? Bool == true && sent["pressed"] == nil)
  }

  @Test func sendsWhereTheLastToolStandsWholeOrNotAtAll() async throws {
    for (count, isSent) in [(20_000, true), (20_001, false)] {
      await server.line("talk", .events([#"{"type":"end","answer":"x"}"#]))
      let pressed = String(repeating: "あ", count: count)
      try await reader.talk("x", about: "", things: [], earlier: [], pressed: pressed) { _ in }
      #expect(try await body()["pressed"] as? String == (isSent ? pressed : nil))
    }
  }

  @Test(arguments: [
    (VoiceChoice(), ["from": "ours", "name": "polite"]),
    (VoiceChoice(way: .usual), ["from": "ours", "name": "usual"]),
    (VoiceChoice(way: .polite, words: "ねこ"), ["from": "ours", "name": "polite"]),
    (VoiceChoice(way: .brief), ["from": "ours", "name": "brief"]),
    (VoiceChoice(way: .lively), ["from": "ours", "name": "lively"]),
    (VoiceChoice(way: .own, words: " ねこ \n"), ["from": "person", "words": "ねこ"]),
    (VoiceChoice(way: .own, words: " \n"), ["from": "ours", "name": "polite"]),
    (VoiceChoice(way: .own, words: " \u{FEFF}"), ["from": "ours", "name": "polite"]),
  ]) func sendsTheVoiceThatWasPicked(_ choice: VoiceChoice, _ sent: [String: String]) async throws {
    await server.line("talk", .events([#"{"type":"end","answer":"x"}"#]))
    try await reader.talk(
      "x", about: "", things: [], earlier: [], voice: choice.voice, canPress: false
    ) { _ in }
    #expect(try await body()["canPress"] as? Bool == false)
    #expect(try await body()["voice"] as? [String: String] == sent)
  }

  @Test func takesNoMoreOfAVoiceThanTheServerDoes() {
    let family = "👨‍👩‍👧‍👦"
    var choice = VoiceChoice(way: .own, words: String(repeating: "あ", count: 201))
    #expect(choice.words.utf16.count == 200)
    choice.words = String(repeating: "あ", count: 199) + family
    #expect(choice.words == String(repeating: "あ", count: 199))
    choice.words = "ねこ"
    #expect(choice.voice == .own("ねこ"))
  }

  @Test func tellsEachStepOfAnAnswerInItsOrder() async throws {
    await server.line(
      "talk",
      .events([
        #"{"type":"drawing"}"#, #"{"type":"piece","buttons":[]}"#, #"{"type":"lost"}"#,
        #"{"type":"tool","made":"{}","data":"[]"}"#, #"{"type":"end","answer":"x"}"#,
      ]))
    var steps: [String] = []
    try await reader.talk("x", about: "", things: [], earlier: []) { step in
      switch step {
      case .words: steps.append("words")
      case .drawing: steps.append("drawing")
      case .piece: steps.append("piece")
      case .tool(let made, let data): steps.append("tool \(made) \(data)")
      case .lost: steps.append("lost")
      case .end: steps.append("end")
      }
    }
    #expect(steps == ["drawing", "piece", "lost", "tool {} []", "end"])
  }

  @Test func anAnswerCutShortIsNoAnswer() async {
    await server.line("talk", .events([#"{"type":"words","words":"ここ"}"#]))
    await #expect(throws: SharedRefusal.failed) {
      try await reader.talk("x", about: "", things: [], earlier: []) { _ in }
    }
  }

  @Test func makesAToolFromWhatItIsGiven() async throws {
    await server.line("makeTool", .json(200, #"{"tool":"{}"}"#))
    let made = try await reader.makeTool(
      "分けたい", about: "店", data: "{}", earlier: (0..<8).map { ("\($0)", "{}") }, pressed: nil)
    #expect(made == "{}")
    let sent = try await body()
    let earlier = try #require(sent["earlier"] as? [[String: Any]])
    #expect(earlier.compactMap { $0["said"] as? String } == (2..<8).map(String.init))
    #expect(sent["pressed"] == nil)
  }

  @Test func cutsWhatATalkSendsToTheServersLimits() async throws {
    await server.line("talk", .events([#"{"type":"end","answer":""}"#]))
    var big = thing
    (big.name, big.kind, big.group) = (long, long, long)
    big.facts = Array(repeating: (long, long), count: 20)
    try await reader.talk(long, about: long, things: [big], earlier: [(long, long)]) { _ in }
    let sent = try await body()
    #expect(length(sent["said"]) == 2000 && length(sent["about"]) == 600)
    let earlier = try #require((sent["earlier"] as? [[String: Any]])?.first)
    #expect(length(earlier["said"]) == 2000 && length(earlier["answer"]) == 20_000)
    let one = try #require((sent["things"] as? [[String: Any]])?.first)
    #expect(length(one["name"]) == 200 && length(one["kind"]) == 60 && length(one["group"]) == 60)
    let facts = try #require(one["facts"] as? [[String: Any]])
    #expect(facts.count == 12 && length(facts[0]["name"]) == 60 && length(facts[0]["text"]) == 500)
  }

  @Test func whatHasNoNameIsLeftOutRatherThanRefusedWithTheRest() async throws {
    await server.line("talk", .events([#"{"type":"end","answer":""}"#]))
    var blank = thing, half = thing
    blank.name = " \u{3000}"
    half.facts = [("", "x"), ("費用", " \n"), ("人数", "60 名")]
    try await reader.talk("x", about: "y", things: [blank, half], earlier: []) { _ in }
    let things = try #require(try await body()["things"] as? [[String: Any]])
    #expect(things.count == 1)
    let facts = try #require(things[0]["facts"] as? [[String: String]])
    #expect(facts == [["name": "人数", "text": "60 名"]])
  }
  @Test func whatIsBlankAsFarAsItIsSentIsNoReasonToRefuse() async throws {
    await server.line("talk", .events([#"{"type":"end","answer":""}"#]))
    var far = thing, marked = thing
    far.name = String(repeating: " ", count: 300) + "名"
    far.facts = [("費用", String(repeating: "\n", count: 600) + "10")]
    marked.name = "\u{FEFF}"
    try await reader.talk("x", about: "y", things: [far, marked], earlier: []) { _ in }
    let things = try #require(try await body()["things"] as? [[String: Any]])
    #expect(things.map { $0["name"] as? String } == ["名"])
    #expect((things[0]["facts"] as? [[String: String]])?.first?["text"] == "10")
  }
  @Test func aNotebookOrAFieldWithoutANameIsLeftOut() async throws {
    let field = NotebookShape.Field(name: "題", type: .text),
      blank = NotebookShape.Field(
        name: " ", type: .text)
    _ = try? await reader.read(
      HandedThing(
        request: "x", wordsInPicture: nil, picture: nil,
        notebooks: [
          .init(name: " ", isMoney: false, fields: [field]),
          .init(name: "空", isMoney: false, fields: [blank]),
          .init(name: "本", isMoney: false, fields: [blank, field]),
        ], declined: []))
    let books = try #require(try await body()["notebooks"] as? [[String: Any]])
    #expect(books.map { $0["name"] as? String } == ["本"])
    #expect((books[0]["fields"] as? [[String: String]])?.map { $0["name"] } == ["題"])
  }

  /// The body as a string of so many things with so many letters to each fact, after `earlier` answers.
  private func talkOf(_ count: Int, _ letters: Int, earlier: Int) async throws -> [String: Any] {
    await server.line("talk", .events([#"{"type":"end","answer":""}"#]))
    var big = thing
    big.facts = (0..<12).map { ("事実\($0)", String(repeating: "あ", count: letters)) }
    let answer = String(repeating: "い", count: 20_000)
    try await reader.talk(
      "x", about: "y", things: Array(repeating: big, count: count),
      earlier: (0..<earlier).map { ("\($0)", answer) }
    ) { _ in }
    let bytes = try #require(await server.requests.last?.body.utf8.count)
    #expect(bytes <= 1024 * 1024)
    return try await body()
  }
  private func said(_ sent: [String: Any]) -> [String] {
    (sent["earlier"] as? [[String: Any]])?.compactMap { $0["said"] as? String } ?? []
  }
  private func letters(_ sent: [String: Any]) -> [Int] {
    let things = sent["things"] as? [[String: Any]] ?? []
    return Set(
      things.flatMap { $0["facts"] as? [[String: String]] ?? [] }.map { $0["text"]?.count ?? 0 }
    )
    .sorted()
  }

  @Test func whatFitsIsSentWhole() async throws {
    let sent = try await talkOf(10, 500, earlier: 12)
    #expect(said(sent) == (0..<12).map(String.init) && letters(sent) == [500])
  }
  @Test func longFactsOfManyThingsAreCutToFit() async throws {
    let sent = try await talkOf(100, 500, earlier: 0)
    #expect((sent["things"] as? [Any])?.count == 100 && letters(sent) == [125])
  }
  @Test func aFactThatIsBlankOnceItIsCutIsLeftOut() async throws {
    await server.line("talk", .events([#"{"type":"end","answer":""}"#]))
    var big = thing, odd = thing
    big.facts = (0..<12).map { ("事実\($0)", String(repeating: "あ", count: 500)) }
    // One letter, longer than what a fact is cut to.
    odd.facts = [("費用", "a" + String(repeating: "\u{301}", count: 400))]
    try await reader.talk(
      "x", about: "y", things: [odd] + Array(repeating: big, count: 99), earlier: []
    ) { _ in }
    let things = try #require(try await body()["things"] as? [[String: Any]])
    #expect(things.count == 100 && (things[0]["facts"] as? [Any])?.isEmpty == true)
  }
  @Test func whatWasSaidLongAgoGoesFirst() async throws {
    let sent = try await talkOf(100, 200, earlier: 12)
    #expect(said(sent) == (7..<12).map(String.init) && letters(sent) == [125])
  }
  @Test func theWorstStillFits() async throws {
    await server.line("talk", .events([#"{"type":"end","answer":""}"#]))
    // Written as six bytes each.
    let worst = String(repeating: "\u{1}", count: 20_000)
    var big = thing
    (big.name, big.kind, big.group) = (worst, worst, worst)
    big.facts = Array(repeating: (worst, worst), count: 12)
    try await reader.talk(
      worst, about: worst, things: Array(repeating: big, count: 100),
      earlier: Array(repeating: (worst, worst), count: 12)
    ) { _ in }
    let bytes = try #require(await server.requests.last?.body.utf8.count)
    #expect(bytes <= 1024 * 1024)
  }

  @Test func cutsWhatAToolAndANotebookSend() async throws {
    await server.line("makeTool", .json(200, #"{"tool":"{}"}"#))
    _ = try await reader.makeTool(
      long, about: long, data: "{}", earlier: [(long, "{}")], pressed: "p")
    var sent = try await body()
    #expect(length(sent["said"]) == 2000 && length(sent["about"]) == 600)
    #expect(length((sent["earlier"] as? [[String: Any]])?.first?["said"]) == 2000)
    #expect(sent["pressed"] as? String == "p")
    await server.line("readForNotebook", .json(200, #"{"does":"ask","values":[]}"#))
    _ = try await reader.read(
      HandedThing(request: nil, wordsInPicture: long, picture: nil, notebooks: [], declined: []))
    sent = try await body()
    #expect(length(sent["wordsInPicture"]) == 10_000)
  }

  @Test(arguments: [(401, SharedRefusal.signedOut), (429, .dailyLimit), (500, .failed)])
  func saysWhyNothingCame(status: Int, why: SharedRefusal) async {
    let reader = reader, no = FakeServer.Response.json(status, Said.problem("broken"))
    for operation in ["readShared", "readForNotebook", "talk", "makeTool"] {
      await server.line(operation, no)
    }
    await #expect(throws: why) {
      try await reader.read(
        SharedThing(link: nil, title: "x", text: nil, wordsInPicture: nil, note: nil))
    }
    await #expect(throws: why) {
      try await reader.read(
        HandedThing(request: "x", wordsInPicture: nil, picture: nil, notebooks: [], declined: []))
    }
    await #expect(throws: why) {
      try await reader.talk("x", about: "", things: [], earlier: []) { _ in }
    }
    await #expect(throws: why) {
      try await reader.makeTool("x", about: "", data: "{}", earlier: [], pressed: nil)
    }
    #expect(signOuts.count == (status == 401 ? 4 : 0))
  }

  @Test func theReaderComesAndGoesWithTheSignIn() async {
    let tokens = FakeTokens()
    let account = Account(
      server: address, transport: server, tokens: tokens, calendar: FakeCalendar())
    #expect(account.reader == nil)
    await server.line("signIn", .json(200, #"{"token":"ours"}"#))
    try? await account.signIn(identityToken: "a", nonce: "0123456789abcdef")
    #expect(account.reader != nil)
    await server.line("readShared", .json(401, Said.problem("signedOut")))
    _ = try? await account.reader?.read(
      SharedThing(link: nil, title: "x", text: nil, wordsInPicture: nil, note: nil))
    #expect(account.reader == nil && account.talk == nil && tokens.token == nil)
  }

  private let picture = HandedThing(
    request: "x", wordsInPicture: "合計", picture: Data([1, 2]), notebooks: [], declined: ["本"])

  /// iOS carries it instead of the client, so it has to be the same to the byte.
  @Test func aLetterIsWhatWouldHaveBeenSent() async throws {
    await server.line("readForNotebook", .json(200, #"{"does":"ask","values":[]}"#))
    _ = try await reader.read(picture)
    let sent = try #require(await server.requests.last)
    let away = SharedReader(
      server: .init(
        url: try #require(URL(string: "https://example.com")), transport: server, token: "ours")
    ) {}
    let letter = try await away.letter(picture)
    #expect(await server.requests.count == 1)
    #expect(letter.request.url?.absoluteString == "https://example.com" + sent.path)
    #expect(letter.request.httpMethod == "POST")
    #expect(letter.request.value(forHTTPHeaderField: "Authorization") == "Bearer ours")
    #expect(
      letter.request.value(forHTTPHeaderField: "Content-Type")?.hasPrefix("application/json")
        == true)
    #expect(
      try JSONSerialization.jsonObject(with: letter.body) as? NSDictionary
        == JSONSerialization.jsonObject(with: Data(sent.body.utf8)) as? NSDictionary)
  }

  @Test func aLetterCarriesTheLargestPictureAndSaysWhereAndInWhatLanguage() async throws {
    let away = SharedReader(
      server: .init(
        url: try #require(URL(string: "https://example.com/")), transport: server, token: "ours")
    ) {}
    let large = HandedThing(
      request: nil, wordsInPicture: nil, picture: Data(count: 360_000), notebooks: [],
      declined: [])
    let letter = try await away.letter(large)
    #expect(letter.request.url?.absoluteString == "https://example.com/v1/notebook-readings")
    let body = try #require(try JSONSerialization.jsonObject(with: letter.body) as? [String: Any])
    #expect((body["picture"] as? String)?.count == 480_000)
    #expect(body["timeZone"] as? String == TimeZone.current.identifier)
    let isJapanese = Locale.current.language.languageCode == .japanese
    #expect(body["language"] as? String == (isJapanese ? "ja" : "en"))
  }

  @Test func takesNoReplyThatIsAPage() async {
    await #expect(throws: SharedRefusal.failed) {
      try await SharedReader.reading(
        status: 200, type: "text/html", body: Data(#"{"does":"ask","values":[]}"#.utf8))
    }
  }

  @Test func readsTheReplyToALetter() async throws {
    let reading = try await SharedReader.reading(
      status: 200, type: "application/json",
      body: Data(#"{"does":"answer","words":"2 冊","values":[]}"#.utf8))
    guard case .answer("2 冊") = reading else {
      Issue.record("\(reading)")
      return
    }
  }

  @Test(arguments: [
    (401, #"{"code":"signedOut"}"#, SharedRefusal.signedOut),
    (429, #"{"code":"dailyLimit"}"#, .dailyLimit), (500, "{}", .failed), (200, "{", .failed),
    (200, #"{"does":"write","values":[]}"#, .failed),
  ])
  func tellsWhyALetterWasRefused(_ status: Int, _ body: String, _ why: SharedRefusal) async {
    await #expect(throws: why) {
      try await SharedReader.reading(
        status: status, type: "application/json", body: Data(body.utf8))
    }
  }

  @Test(arguments: [("Bearer ours", 1), ("Bearer older", 0), (nil, 1)])
  func aRefusedLetterEndsOnlyItsOwnSignIn(_ header: String?, _ count: Int) {
    var letter = URLRequest(url: address)
    letter.setValue(header, forHTTPHeaderField: "Authorization")
    reader.refused(letter)
    #expect(signOuts.count == count)
  }
}
