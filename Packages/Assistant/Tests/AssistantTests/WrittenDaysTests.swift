import Foundation
import Testing

@testable import Assistant

/// What leaves the iPhone when a day is written up, and what comes back.
struct WrittenDaysTests {
  private let server = FakeServer()
  private final class SignOuts { var count = 0 }
  private let signOuts = SignOuts()
  private var reader: SharedReader {
    .init(server: .init(url: address, transport: server, token: "ours")) { [signOuts] in
      signOuts.count += 1
    }
  }
  private func sent() async throws -> [[String: Any]] {
    let request = try #require(await server.requests.last)
    let body = try JSONSerialization.jsonObject(with: Data(request.body.utf8)) as? [String: Any]
    #expect(body?["date"] as? String == "2026-12-28")
    return try #require(body?["happened"] as? [[String: Any]])
  }
  private func thing(_ name: String) -> Happened {
    .init(at: "18:05", who: .person, did: .kept, name: name)
  }

  @Test func whatIsToldOfIsFoundAgain() async throws {
    await server.line(
      "writeDay",
      .json(
        200,
        #"{"title":"題","parts":[{"heading":"見出し","words":"文","of":["2","9"]}],"rest":["1"]}"#))
    // The second has no name, and is not sent.
    let day = try await reader.write("2026-12-28", [thing("あ"), thing(" "), thing("い")])
    #expect(try await sent().map { $0["id"] as? String } == ["1", "2"])
    #expect(
      day
        == WrittenDay(
          title: "題", parts: [.init(heading: "見出し", words: "文", of: [2])],
          rest: [0, 1]))
  }

  @Test func aQuietDaySendsFieldsAndTitlesAlone() async throws {
    await server.line(
      "writeQuietDay",
      .json(
        200,
        #"{"title":"題","parts":[{"words":"文","sources":[{"title":"頁","url":"https://example.com/a"}]}]}"#
      ))
    let found = try await reader.find(
      "2026-12-28", likes: (0..<6).map { "分野\($0)" },
      pockets: (0..<13).map { .init(name: "ポケット\($0)", holds: 1, kinds: ["本"]) },
      after: (0..<15).map { "題\($0)" })
    let link = try #require(URL(string: "https://example.com/a"))
    #expect(
      found
        == FoundPiece(
          title: "題",
          parts: [.init(heading: nil, words: "文", sources: [.init(title: "頁", link: link)])]))
    let request = try #require(await server.requests.last)
    let body = try #require(
      try JSONSerialization.jsonObject(with: Data(request.body.utf8)) as? [String: Any])
    #expect(Set(body.keys) == ["timeZone", "language", "date", "likes", "pockets", "titles"])
    #expect((body["pockets"] as? [[String: Any]])?.count == 12)
    #expect((body["likes"] as? [String])?.count == 5 && (body["titles"] as? [String])?.count == 14)
  }

  @Test func sendsWithinTheServersLimits() async throws {
    await server.line("writeDay", .json(200, #"{"title":"題","parts":[],"rest":[]}"#))
    let long = String(repeating: "あ", count: 1000)
    var big = thing(long)
    (big.place, big.words) = (long, long)
    big.facts = Dictionary(uniqueKeysWithValues: (10..<30).map { ("\($0)", long) })
    let day = try await reader.write("2026-12-28", Array(repeating: big, count: 61))
    let all = try await sent()
    #expect(all.count == 60 && day.rest.count == 61)
    let first = try #require(all.first), facts = try #require(first["facts"] as? [[String: Any]])
    let length = { (value: Any?) in (value as? String)?.utf16.count }
    #expect(length(first["name"]) == 200 && length(first["place"]) == 60)
    #expect(length(first["words"]) == 500 && facts.count == 12 && length(facts[0]["text"]) == 200)
  }

  @Test func saysWhyItWasNotWritten() async throws {
    await server.line("writeDay", .json(401, #"{"code":"signedOut"}"#))
    await #expect(throws: SharedRefusal.signedOut) {
      try await reader.write("2026-12-28", [thing("あ")])
    }
    #expect(signOuts.count == 1)
    await server.line("writeDay", .json(429, #"{"code":"dailyLimit"}"#))
    await #expect(throws: SharedRefusal.dailyLimit) {
      try await reader.write("2026-12-28", [thing("あ")])
    }
    await server.line("writeDay", .json(500, #"{"code":"broken"}"#))
    await #expect(throws: SharedRefusal.failed) {
      try await reader.write("2026-12-28", [thing("あ")])
    }
    // Nothing that has a name: there is nothing to ask.
    let asked = await server.requests.count
    await #expect(throws: SharedRefusal.failed) {
      try await reader.write("2026-12-28", [thing("")])
    }
    #expect(await server.requests.count == asked)
  }
}
