import Cards
import Foundation

/// A piece of an answer to look at or to press, as `cards.mjs` gives it. The cards in it are told by their own ids, so
/// that they can be opened.
public nonisolated enum Block: Codable, Equatable, Sendable {
  public struct Shown: Codable, Equatable, Sendable, Identifiable {
    public struct Fact: Codable, Equatable, Sendable { public var name: String, value: Worth }
    public var id: Card.ID
    public var name: String
    public var facts: [Fact]
  }
  public struct Time: Codable, Equatable, Sendable {
    public var at: String, label: String
    public var note: String?
  }
  public struct Bar: Codable, Equatable, Sendable { public var label: String, value: Double }
  public struct Memory: Codable, Equatable, Sendable, Identifiable {
    public var id: String, text: String
    /// What it is about, when that is not the person.
    public var of: String?
    /// What it said before the answer it is shown in wrote over it.
    public var was: String?
    public init(id: String, text: String, of: String? = nil, was: String? = nil) {
      (self.id, self.text, self.of, self.was) = (id, text, of, was)
    }
  }
  case words(String), cards([Shown]), times([Time]), bars([Bar], unit: String?)
  /// Which of them the person ticked off is told by where they stand.
  case check([String], ticked: Set<Int>)
  case choice([String]), memories([Memory])
  /// From a newer version.
  case unknown

  private enum Key: String, CodingKey {
    case type, text, cards, items, unit, ticked, options, memories
  }

  public init(from decoder: any Decoder) throws {
    let box = try decoder.container(keyedBy: Key.self)
    self =
      switch try box.decode(String.self, forKey: .type) {
      case "words": .words(try box.decode(String.self, forKey: .text))
      case "cards": .cards(try box.decode([Shown].self, forKey: .cards))
      case "times": .times(try box.decode([Time].self, forKey: .items))
      case "bars":
        .bars(
          try box.decode([Bar].self, forKey: .items),
          unit: try box.decodeIfPresent(String.self, forKey: .unit))
      case "check":
        .check(
          try box.decode([String].self, forKey: .items),
          ticked: try box.decodeIfPresent(Set<Int>.self, forKey: .ticked) ?? [])
      case "choice": .choice(try box.decode([String].self, forKey: .options))
      case "memories": .memories(try box.decode([Memory].self, forKey: .memories))
      default: .unknown
      }
  }
  public func encode(to encoder: any Encoder) throws {
    var box = encoder.container(keyedBy: Key.self)
    func put(_ type: String, _ key: Key, _ value: some Encodable) throws {
      try box.encode(type, forKey: .type)
      try box.encode(value, forKey: key)
    }
    switch self {
    case .words(let text): try put("words", .text, text)
    case .cards(let cards): try put("cards", .cards, cards)
    case .times(let items): try put("times", .items, items)
    case .bars(let items, let unit):
      try put("bars", .items, items)
      try box.encodeIfPresent(unit, forKey: .unit)
    case .check(let items, let ticked):
      try put("check", .items, items)
      if !ticked.isEmpty { try box.encode(ticked.sorted(), forKey: .ticked) }
    case .choice(let options): try put("choice", .options, options)
    case .memories(let memories): try put("memories", .memories, memories)
    case .unknown: try box.encode("unknown", forKey: .type)
    }
  }

  /// What was seen, for Claude to be told of when the talk goes on.
  public var told: String {
    switch self {
    case .words(let text): text
    case .cards(let cards): "[見せたカード: \(cards.map(\.name).joined(separator: "、"))]"
    case .times(let items):
      "[見せた流れ: \(items.map { "\($0.at) \($0.label)" }.joined(separator: "、"))]"
    case .bars(let items, let unit):
      "[見せた量: \(items.map { "\($0.label) \($0.value.formatted(.number.grouping(.never).locale(Locale(identifier: "en_US_POSIX"))))\(unit ?? "")" }.joined(separator: "、"))]"
    case .check(let items, let ticked):
      "[見せた一覧: \(items.enumerated().map { ticked.contains($0) ? "\($1)(済み)" : $1 }.joined(separator: "、"))]"
    case .choice(let options): "[選んでもらうもの: \(options.joined(separator: "、"))]"
    case .memories(let memories):
      "[見せた、覚えていること: \(memories.map(\.text).joined(separator: "、"))]"
    case .unknown: ""
    }
  }
}
