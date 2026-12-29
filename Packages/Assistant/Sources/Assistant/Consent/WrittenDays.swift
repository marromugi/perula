import Foundation
import ServerAPI

/// What leaves the iPhone of one thing that came about in a day. Never a picture, nor where anything is.
public struct Happened: Equatable, Sendable {
  public enum Who: String, Sendable { case person, perula, other }
  public enum Did: String, Sendable { case kept, recorded, changed, finished }
  /// Like 18:05, on the person's clock.
  public var at: String
  public var who: Who
  public var did: Did
  public var name: String
  /// What it was put in.
  public var place: String?
  /// What the app or the person said of it.
  public var words: String?
  public var facts: [String: String]
  public init(
    at: String, who: Who, did: Did, name: String, place: String? = nil, words: String? = nil,
    facts: [String: String] = [:]
  ) {
    (self.at, self.who, self.did, self.name) = (at, who, did, name)
    (self.place, self.words, self.facts) = (place, words, facts)
  }
}

/// A day as Claude wrote it up. What it tells of is known by its place among what was sent.
public struct WrittenDay: Equatable, Sendable {
  public struct Part: Equatable, Sendable {
    /// None where the title says it.
    public var heading: String?
    public var words: String
    public var of: [Int]
    public init(heading: String?, words: String, of: [Int]) {
      (self.heading, self.words, self.of) = (heading, words, of)
    }
  }
  public var title: String
  public var parts: [Part]
  /// What no part tells of, with what was too much to send.
  public var rest: [Int]
  public init(title: String, parts: [Part], rest: [Int]) {
    (self.title, self.parts, self.rest) = (title, parts, rest)
  }
}

/// Something found on the web, and where.
public struct FoundPiece: Equatable, Sendable {
  public struct Source: Codable, Equatable, Sendable {
    public var title: String
    public var link: URL
    public init(title: String, link: URL) { (self.title, self.link) = (title, link) }
  }
  public struct Part: Equatable, Sendable {
    public var heading: String?
    public var words: String
    public var sources: [Source]
    public init(heading: String?, words: String, sources: [Source]) {
      (self.heading, self.words, self.sources) = (heading, words, sources)
    }
  }
  public var title: String
  public var parts: [Part]
  public init(title: String, parts: [Part]) { (self.title, self.parts) = (title, parts) }
}

extension SharedReader {
  /// How many things of one day the server takes.
  static let mostOfADay = 60

  /// Has a day, like 2026-12-24, written up. The server keeps none of it.
  public func write(_ day: String, _ happened: [Happened]) async throws(SharedRefusal) -> WrittenDay
  {
    var sent: [Components.Schemas.Happening] = []
    var places: [String: Int] = [:]
    for (place, one) in happened.enumerated() where sent.count < Self.mostOfADay {
      let id = "\(sent.count + 1)"
      guard let one = one.sent(as: id) else { continue }
      sent.append(one)
      places[id] = place
    }
    guard !sent.isEmpty else { throw .failed }
    let input = Components.Schemas.DayInput(
      timeZone: TimeZone.current.identifier,
      language: Locale.current.language.languageCode == .japanese ? .ja : .en, date: day,
      happened: sent)
    return try await refusing {
      let article = try await server.writeDay(input)
      let parts = article.parts.map { part in
        WrittenDay.Part(
          heading: part.heading, words: part.words,
          of: part.of.compactMap { places[$0] })
      }
      let told = Set(parts.flatMap(\.of))
      return WrittenDay(
        title: article.title, parts: parts,
        rest: happened.indices.filter { !told.contains($0) })
    }
  }

  /// Has something found on the web to read on a day nothing came about. `likes` are fields, such as cafes, and `titles`
  /// those of the last ones. Nothing else of the person is sent.
  public func find(
    _ day: String, likes: [String], pockets: [PocketOutline], after titles: [String]
  ) async throws(SharedRefusal) -> FoundPiece {
    let input = Components.Schemas.QuietDayInput(
      timeZone: TimeZone.current.identifier,
      language: Locale.current.language.languageCode == .japanese ? .ja : .en, date: day,
      likes: Array(likes.compactMap { $0.sent(toUTF16: 40) }.prefix(5)),
      pockets: pockets.compactMap { pocket in
        pocket.name.sent(toUTF16: 60).map { name in
          .init(
            name: name, holds: pocket.holds,
            kinds: Array(pocket.kinds.compactMap { $0.sent(toUTF16: 40) }.prefix(5)))
        }
      }.prefix(12).map(\.self),
      titles: Array(titles.compactMap { $0.sent(toUTF16: 100) }.prefix(14)))
    return try await refusing {
      let article = try await server.writeQuietDay(input)
      return FoundPiece(
        title: article.title,
        parts: article.parts.map { part in
          .init(
            heading: part.heading, words: part.words,
            sources: part.sources.compactMap { source in
              URL(string: source.url).map { .init(title: source.title, link: $0) }
            })
        })
    }
  }

  private func refusing<T>(_ ask: () async throws -> T) async throws(SharedRefusal) -> T {
    do {
      return try await ask()
    } catch Refusal.signedOut {
      onSignedOut()
      throw .signedOut
    } catch Refusal.dailyLimit {
      throw .dailyLimit
    } catch {
      throw .failed
    }
  }
}

extension Happened {
  /// Nothing where it has no name, since the server would refuse the others with it.
  fileprivate func sent(as id: String) -> Components.Schemas.Happening? {
    guard let name = name.sent(toUTF16: 200) else { return nil }
    return .init(
      id: id, at: at, who: .init(rawValue: who.rawValue) ?? .person,
      did: .init(rawValue: did.rawValue) ?? .changed, name: name, place: place?.sent(toUTF16: 60),
      words: words?.sent(toUTF16: 500),
      facts: facts.sorted { $0.key < $1.key }.lazy.compactMap { name, text in
        guard let name = name.sent(toUTF16: 60), let text = text.sent(toUTF16: 200) else {
          return nil
        }
        return .init(name: name, text: text)
      }.prefix(12).map(\.self))
  }
}

/// What a pocket is called and what kinds of things it holds, without the things.
public struct PocketOutline: Equatable, Sendable {
  public var name: String
  public var holds: Int
  public var kinds: [String]
  public init(name: String, holds: Int, kinds: [String]) {
    (self.name, self.holds, self.kinds) = (name, holds, kinds)
  }
}
