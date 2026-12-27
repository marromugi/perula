import Foundation
import ServerAPI
import Testing

@testable import Assistant

struct ConsentTests {
  private let server = FakeServer()

  private func account(_ tokens: FakeTokens) -> Account {
    Account(server: address, transport: server, tokens: tokens, calendar: FakeCalendar())
  }

  @Test func sendsNothingBeforeThePersonContinues() async {
    let account = account(FakeTokens())
    #expect(account.talk == nil)
    #expect(await server.requests.isEmpty)
  }

  @Test func opensTheTalkOnceSignedIn() async throws {
    await server.line("signIn", .json(200, #"{"token":"ours"}"#))
    let tokens = FakeTokens()
    let account = account(tokens)
    try await account.signIn(identityToken: "apple's", nonce: "0123456789abcdef")
    #expect(account.talk != nil && tokens.token == "ours")
    let request = try #require(await server.requests.first)
    #expect(request.authorization == nil)
    #expect(request.body.contains("apple's") && request.body.contains("0123456789abcdef"))
    await server.line("readConversation", .json(200, Said.conversation()))
    await account.talk?.load()
    #expect(await server.requests.last?.authorization == "Bearer ours")
  }

  @Test(arguments: [401, 500]) func staysSignedOutWhenRefused(status: Int) async {
    await server.line("signIn", .json(status, Said.problem("signedOut")))
    let account = account(FakeTokens())
    await #expect(throws: (any Error).self) {
      try await account.signIn(identityToken: "apple's", nonce: "0123456789abcdef")
    }
    #expect(account.talk == nil)
  }

  @Test func staysSignedOutWhenTheTokenCannotBeKept() async {
    await server.line("signIn", .json(200, #"{"token":"ours"}"#))
    let tokens = FakeTokens()
    tokens.isFull = true
    let account = account(tokens)
    await #expect(throws: FakeTokens.Full.self) {
      try await account.signIn(identityToken: "apple's", nonce: "0123456789abcdef")
    }
    #expect(account.talk == nil)
  }

  @Test func forgetsTheTokenTheServerRefuses() async throws {
    await server.line("readConversation", .json(401, Said.problem("signedOut")))
    let tokens = FakeTokens("old")
    let account = account(tokens)
    await account.talk?.load()
    #expect(account.talk == nil && account.reader == nil && tokens.token == nil)
  }

  @Test func keepsANewSignInWhenTheOldOneIsRefusedLate() async throws {
    let refused = FakeServer.Response.json(401, Said.problem("signedOut"))
    await server.line("sendMessage", .held(refused), refused)
    await server.line("signIn", .json(200, #"{"token":"new"}"#))
    let tokens = FakeTokens("old")
    let account = account(tokens)
    let old = try #require(account.talk)
    old.send("一")
    try await until("the first message") { await server.requests.count == 1 }
    old.send("二")
    try await until("the sign-out") { account.talk == nil }
    try await account.signIn(identityToken: "apple's", nonce: "0123456789abcdef")
    await server.open()
    try await until("the late refusal") { !old.isFollowing }
    #expect(tokens.token == "new" && account.talk != nil)
  }

  @Test func readsForThePersonWhoSignedIn() async throws {
    await server.line("signIn", .json(200, #"{"token":"new"}"#))
    await server.line(
      "readShared", .json(200, #"{"kind":"other","places":[]}"#),
      .json(401, Said.problem("signedOut")))
    let shared = SharedThing(link: nil, title: "x", text: nil, wordsInPicture: nil, note: nil)
    let tokens = FakeTokens("old")
    let account = account(tokens)
    let old = try #require(account.reader)
    _ = try await old.read(shared)
    #expect(await server.requests.last?.authorization == "Bearer old")
    try await account.signIn(identityToken: "apple's", nonce: "0123456789abcdef")
    await #expect(throws: SharedRefusal.signedOut) { try await old.read(shared) }
    #expect(tokens.token == "new" && account.reader != nil && account.talk != nil)
  }

  private static let noon = Date(timeIntervalSince1970: 1_797_908_400)

  private func share(_ plans: [Plan]) -> Components.Schemas.PhoneReply {
    .init(
      .plans(plans),
      for: .init(id: "1", from: Self.noon, to: Self.noon.addingTimeInterval(3600)))
  }

  private func plan(_ title: String = "x", from: Double, to: Double) -> Plan {
    Plan(
      title: title, start: Self.noon.addingTimeInterval(from),
      end: Self.noon.addingTimeInterval(to), isAllDay: false)
  }

  @Test func sendsOnlyWhatTouchesTheSpanAskedFor() {
    let reply = share([
      plan("after", from: 3600, to: 7200), plan("late", from: 3599, to: 7200),
      plan("before", from: -60, to: 0), plan("early", from: -60, to: 1),
      plan("instant", from: 0, to: 0),
    ])
    #expect(reply.events.map(\.title) == ["early", "instant", "late"])
    #expect(reply.isComplete)
  }

  @Test func sendsTheTimesAsTheyAre() {
    let day = Plan(
      title: "旅行", start: Self.noon, end: Self.noon.addingTimeInterval(600), isAllDay: true)
    #expect(
      share([day]).events == [
        .init(title: "旅行", start: day.start, end: day.end, isAllDay: true)
      ])
  }

  @Test func saysWhenThereWereTooManyToSend() {
    #expect(share((0..<200).map { plan(from: Double($0), to: 3000) }).isComplete)
    let reply = share((0..<201).reversed().map { plan("\($0)", from: Double($0), to: 3000) })
    #expect(reply.events.count == 200 && !reply.isComplete)
    #expect(reply.events.first?.title == "0")
  }

  @Test func cutsATitleWhereTheServerWould() {
    let reply = share([plan(String(repeating: "😀", count: 300), from: 0, to: 60)])
    #expect(reply.events[0].title == String(repeating: "😀", count: 250))
  }
}
