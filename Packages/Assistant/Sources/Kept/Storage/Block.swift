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
  /// The look of a screen that is kept.
  public struct Form: Codable, Equatable, Sendable, Identifiable {
    public var id: String, name: String, when: String
    public init(id: String, name: String, when: String) {
      (self.id, self.name, self.when) = (id, name, when)
    }
  }
  /// Somewhere on a map. Where it is stays out of what is said and kept here.
  public struct Stop: Codable, Equatable, Sendable {
    public var id: Card.ID, name: String
    /// When it begins there, or the person comes, as `10:05`.
    public var at: String?
    public init(id: Card.ID, name: String, at: String? = nil) {
      (self.id, self.name, self.at) = (id, name, at)
    }
  }
  public enum Way: String, Codable, Sendable { case walk, car, transit }
  /// What a question changes of the cards, or would.
  public struct Changes: Codable, Equatable, Sendable {
    /// Two of what a row can be about are no fields of a card.
    public static let name = "名前", home = "ノート"
    public static let plan = "予定", todo = "やること"
    /// For one that is taken away. `was` is when it would have begun.
    public static let removed = "消す"
    /// The same for something kept and for a record. A record has no name of its own, and goes by what is in it.
    public static let removedThing = "ものを消す", removedRecord = "記録を消す"
    public static let done = "済み"
    /// When a plan begins.
    public static let starts = "始まる時"
    /// Something was written on a card, which is read there.
    public static let article = "記事"
    /// Memos were taken off a card, and nothing was written on it.
    public static let memosGone = "メモを消す"
    /// How a pocket is laid out. What it comes to is seen there.
    public static let laid = "並べ方"
    /// The icon of a pocket, or its colour.
    public static let look = "見た目"
    /// The number at the head of a pocket. What it comes to is seen there.
    public static let tally = "上の数字"
    /// For one that is new. What is in it comes in rows of its own.
    public static let pocket = "ポケットを作る", record = "記録を足す", thing = "ものを足す"
    public struct Row: Codable, Equatable, Sendable, Identifiable {
      /// For one that is new, what the script called it.
      public var card: Card.ID
      /// What the card is called.
      public var name: String
      public var what: String
      /// Of one that is new, only when it begins is told here.
      public var was: Worth?, now: Worth?
      /// The project one that is new goes into, and what it is about.
      public var home: String?, about: String?, link: String?
      public var id: String { "\(card) \(what)" }
      public init(
        card: Card.ID, name: String, what: String, was: Worth? = nil, now: Worth? = nil,
        home: String? = nil, about: String? = nil, link: String? = nil
      ) {
        (self.card, self.name, self.what, self.was, self.now) = (card, name, what, was, now)
        (self.home, self.about, self.link) = (home, about, link)
      }
    }
    /// Nothing is changed until it is `done`, nor after it was `undone`.
    public enum State: String, Codable, Sendable {
      case asked, done, undone, dropped
      /// The calendar did not take it.
      case failed
      /// There was nothing left to change.
      case gone
    }
    public var rows: [Row]
    public var state: State
    /// Who else sees it, in words.
    public var seers: String?
    public init(rows: [Row], state: State, seers: String? = nil) {
      (self.rows, self.state, self.seers) = (rows, state, seers)
    }
  }
  /// Each by itself or by a loose thing in it, or nothing for all there are.
  case pockets([Shown]?)
  case words(String), cards([Shown]), times([Time]), bars([Bar], unit: String?)
  /// Which of them the person ticked off is told by where they stand.
  case check([String], ticked: Set<Int>)
  case choice([String]), memories([Memory]), forms([Form]), changes(Changes)
  /// With a way, they are gone to one after another.
  case map([Stop], by: Way?)
  /// Drawn from the cards by `screens.mjs`, which wrote both. `state` is what the person set in it.
  case screen(design: String, state: String?)
  /// From a newer version.
  case unknown

  private enum Key: String, CodingKey {
    case type, text, cards, pockets, items, unit, ticked, options, memories, forms, changes, stops
    case by, design, state
  }

  public init(from decoder: any Decoder) throws {
    let box = try decoder.container(keyedBy: Key.self)
    self =
      switch try box.decode(String.self, forKey: .type) {
      case "words": .words(try box.decode(String.self, forKey: .text))
      case "cards": .cards(try box.decode([Shown].self, forKey: .cards))
      case "pockets": .pockets(try box.decodeIfPresent([Shown].self, forKey: .pockets))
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
      case "forms": .forms(try box.decode([Form].self, forKey: .forms))
      case "map":
        .map(
          try box.decode([Stop].self, forKey: .stops),
          by: try? box.decodeIfPresent(Way.self, forKey: .by))
      case "screen":
        .screen(
          design: try box.decode(String.self, forKey: .design),
          state: try box.decodeIfPresent(String.self, forKey: .state))
      case "changes":
        (try? box.decode(Changes.self, forKey: .changes)).map(Block.changes) ?? .unknown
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
    case .pockets(let pockets):
      try box.encode("pockets", forKey: .type)
      try box.encodeIfPresent(pockets, forKey: .pockets)
    case .times(let items): try put("times", .items, items)
    case .bars(let items, let unit):
      try put("bars", .items, items)
      try box.encodeIfPresent(unit, forKey: .unit)
    case .check(let items, let ticked):
      try put("check", .items, items)
      if !ticked.isEmpty { try box.encode(ticked.sorted(), forKey: .ticked) }
    case .choice(let options): try put("choice", .options, options)
    case .memories(let memories): try put("memories", .memories, memories)
    case .forms(let forms): try put("forms", .forms, forms)
    case .changes(let changes): try put("changes", .changes, changes)
    case .map(let stops, let way):
      try put("map", .stops, stops)
      try box.encodeIfPresent(way, forKey: .by)
    case .screen(let design, let state):
      try put("screen", .design, design)
      try box.encodeIfPresent(state, forKey: .state)
    case .unknown: try box.encode("unknown", forKey: .type)
    }
  }

  /// What was seen, for Claude to be told of when the talk goes on.
  public var told: String {
    switch self {
    case .words(let text): text
    case .cards(let cards): "[見せたカード: \(cards.map(\.name).joined(separator: "、"))]"
    case .pockets(let pockets):
      "[見せたポケット: \(pockets?.map(\.name).joined(separator: "、") ?? "全部")]"
    case .times(let items):
      "[見せた流れ: \(items.map { "\($0.at) \($0.label)" }.joined(separator: "、"))]"
    case .bars(let items, let unit):
      "[見せた量: \(items.map { "\($0.label) \($0.value.formatted(.number.locale(Locale(identifier: "en_US_POSIX"))))\(unit ?? "")" }.joined(separator: "、"))]"
    case .check(let items, let ticked):
      "[見せた一覧: \(items.enumerated().map { ticked.contains($0) ? "\($1)(済み)" : $1 }.joined(separator: "、"))]"
    case .choice(let options): "[選んでもらうもの: \(options.joined(separator: "、"))]"
    case .memories(let memories):
      "[見せた、覚えていること: \(memories.map(\.text).joined(separator: "、"))]"
    case .forms(let forms):
      "[見せた、残してある見せ方: \(forms.map(\.name).joined(separator: "、"))]"
    case .changes(let changes): changes.told
    case .screen(let design, let state):
      "[見せた画面: \((Self.names(in: design) + Self.found(in: design)).joined(separator: "、"))\(Self.settled(state))]"
    case .map(let stops, let way):
      "[見せた地図\(way.map { "(\($0.told)で回る順)" } ?? ""): \(stops.map { [$0.at, $0.name].compactMap(\.self).joined(separator: " ") }.joined(separator: "、"))]"
    case .unknown: ""
    }
  }
}

nonisolated extension Block.Way {
  fileprivate var told: String {
    switch self {
    case .walk: "歩き"
    case .car: "車"
    case .transit: "電車やバス"
    }
  }
  /// Apple's maps, showing how to go through all of them in that order.
  public func page(through all: [Position]) -> URL? {
    guard let first = all.first, let last = all.last, all.count > 1 else { return nil }
    let words = { (at: Position) in "\(at.latitude),\(at.longitude)" }
    let mode =
      switch self {
      case .walk: "walking"
      case .car: "driving"
      case .transit: "transit"
      }
    var page = URLComponents(string: "https://maps.apple.com/directions")
    page?.queryItems =
      [.init(name: "source", value: words(first))]
      + all.dropFirst().dropLast().map { .init(name: "waypoint", value: words($0)) }
      + [.init(name: "destination", value: words(last)), .init(name: "mode", value: mode)]
    return page?.url
  }
}
nonisolated extension Block.Changes {
  fileprivate var told: String {
    let what = rows.map { row in
      let (was, now) = (row.was?.told ?? "なし", row.now?.told ?? "なし")
      return switch row.what {
      case Self.plan, Self.todo:
        "\(row.what)「\(row.name)」を足す("
          + [
            row.now?.told, row.home.map { "ノート「\($0)」" }, row.about.map { "「\($0)」について" }, row.link,
          ]
          .compactMap(\.self).joined(separator: "、") + ")"
      case Self.removed: "「\(row.name)」を消す"
      default: "「\(row.name)」の\(row.what)を \(was) から \(now) へ"
      }
    }
    let how =
      switch state {
      case .asked: "本人の返事を待っている。まだ変えていない"
      case .done: "変えた"
      case .undone: "変えた後で、本人が元に戻した"
      case .dropped: "変えていない"
      case .failed, .gone: "変えられなかった"
      }
    return "[カードの変更(\(how)): \(what.joined(separator: "、"))]"
  }
}
nonisolated extension Worth {
  fileprivate var told: String {
    switch self {
    case .money(let amount, let currency): "\(amount) \(currency)"
    case .number(let number): "\(number)"
    case .words(let words): words
    default: ""
    }
  }
}
nonisolated extension Block {
  /// What stands over the numbers and the groups of a screen, as far as it is not worked out from the cards.
  fileprivate static func names(in design: String) -> [String] {
    struct Part: Decodable { var title, label: String?, children: [Part]? }
    struct Design: Decodable { var groups: [Part] }
    func all(_ parts: [Part]) -> [String] {
      parts.flatMap { [$0.title, $0.label].compactMap(\.self) + all($0.children ?? []) }
    }
    let read = try? JSONDecoder().decode(Design.self, from: Data(design.utf8))
    return all(read?.groups ?? []).filter { !$0.isEmpty && !$0.contains("{") }
  }
  private struct Found: Decodable {
    struct Row: Decodable {
      var name: String
      var price, value, why, month, day, one, other, address, url: String?
    }
    struct Table: Decodable { var rows: [Row]? }
    var tables: [String: Table]?
    init?(_ design: String) {
      guard let read = try? JSONDecoder().decode(Self.self, from: Data(design.utf8)) else {
        return nil
      }
      self = read
    }
  }
  /// Whether a screen shows what was found on the web, which is no card.
  public static func isFound(_ design: String) -> Bool {
    Found(design)?.tables?.values.contains { $0.rows != nil } ?? false
  }
  /// What was found, so that Claude knows of it when the talk goes on.
  fileprivate static func found(in design: String) -> [String] {
    (Found(design)?.tables ?? [:]).sorted { $0.key < $1.key }.flatMap { $0.value.rows ?? [] }
      .map { row in
        [
          row.name, row.price, row.value, row.why, row.month, row.day, row.one, row.other,
          row.address, row.url,
        ].compactMap(\.self).filter { !$0.isEmpty }.joined(separator: " ")
      }.filter { !$0.isEmpty }
  }
  /// What the person set for the whole screen. What is set for one card is left out, since only its long id is known here.
  fileprivate static func settled(_ state: String?) -> String {
    struct Held: Decodable { var depth: Int, all: [String: Worth] }
    let read = state.flatMap { try? JSONDecoder().decode([String: Held].self, from: Data($0.utf8)) }
    let set = (read ?? [:]).filter { $0.value.depth == 0 }.sorted { $0.key < $1.key }.compactMap {
      name, held -> String? in
      switch held.all[""] {
      case .words(let words): "\(name)=\(words)"
      case .number(let number): "\(name)=\(number)"
      case .flag(let isOn): "\(name)=\(isOn)"
      default: nil
      }
    }
    return set.isEmpty ? "" : "。本人が決めた値: \(set.joined(separator: "、"))"
  }
}
