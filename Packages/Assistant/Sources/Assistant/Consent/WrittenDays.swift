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
    public var heading: String
    public var words: String
    /// Stands in the words, and matters most there.
    public var strong: String?
    public var of: [Int]
    public init(heading: String, words: String, strong: String?, of: [Int]) {
      (self.heading, self.words, self.strong, self.of) = (heading, words, strong, of)
    }
  }
  public var title: String
  public var lead: String?
  public var parts: [Part]
  /// What no part tells of, with what was too much to send.
  public var rest: [Int]
  public init(title: String, lead: String?, parts: [Part], rest: [Int]) {
    (self.title, self.lead, self.parts, self.rest) = (title, lead, parts, rest)
  }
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
    do {
      let article = try await server.writeDay(
        .init(
          timeZone: TimeZone.current.identifier,
          language: Locale.current.language.languageCode == .japanese ? .ja : .en, date: day,
          happened: sent))
      let parts = article.parts.map { part in
        WrittenDay.Part(
          heading: part.heading, words: part.words, strong: part.strong,
          of: part.of.compactMap { places[$0] })
      }
      let told = Set(parts.flatMap(\.of))
      return WrittenDay(
        title: article.title, lead: article.lead, parts: parts,
        rest: happened.indices.filter { !told.contains($0) })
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
        guard let name = name.sent(toUTF16: 60), let text = text.sent(toUTF16: 500) else {
          return nil
        }
        return .init(name: name, text: text)
      }.prefix(12).map(\.self))
  }
}
