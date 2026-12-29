import Assistant
import Cards
import Foundation

/// What the scripts of one question would have of the cards, gathered so that the person sees it as one.
public nonisolated struct CardEdits: Equatable, Sendable {
  /// One thing a script did, as `cards.mjs` tells it.
  public enum Edit: Equatable, Sendable { case change(Change), add(Addition) }
  public struct Change: Equatable, Sendable {
    public enum Home: Equatable, Sendable { case note(Card.ID), outside }
    public var id: Card.ID
    public var name: String?
    /// Nothing when it stays where it is.
    public var home: Home?
    /// Nothing in a field is written `.nothing`.
    public var fields: [String: Worth]
    public init(
      id: Card.ID, name: String? = nil, home: Home? = nil, fields: [String: Worth] = [:]
    ) { (self.id, self.name, self.home, self.fields) = (id, name, home, fields) }
  }
  public struct Addition: Equatable, Sendable {
    public var name: String
    public var home: Card.ID?
    public var about: Card.ID?
    /// Something to do has none.
    public var starts: Date?
    public init(name: String, home: Card.ID? = nil, about: Card.ID? = nil, starts: Date? = nil) {
      (self.name, self.home, self.about, self.starts) = (name, home, about, starts)
    }
  }

  static let (note, shelf, kind) = ("メモ", "棚", "分類")

  public private(set) var changes: [Change] = []
  public private(set) var additions: [Addition] = []
  public init() {}

  public var isEmpty: Bool { changes.isEmpty && additions.isEmpty }

  /// What comes later is written over what came before it.
  public mutating func take(_ edits: [Edit]) {
    for edit in edits {
      switch edit {
      case .add(let addition): additions.append(addition)
      case .change(let new):
        guard let index = changes.firstIndex(where: { $0.id == new.id }) else {
          changes.append(new)
          continue
        }
        if let name = new.name { changes[index].name = name }
        if let home = new.home {
          changes[index].home = home
          // A shelf is for what is in no project, and what else is known of a thing is for one that is.
          changes[index].fields = changes[index].fields.filter { field, _ in
            field == Self.note || (field == Self.shelf) == (home == .outside)
          }
        }
        changes[index].fields.merge(new.fields) { $1 }
      }
    }
  }
}

nonisolated extension CardEdits.Edit: Decodable {
  private enum Key: String, CodingKey { case does, id, kind, name, `in`, about, at, fields }

  public init(from decoder: any Decoder) throws {
    let box = try decoder.container(keyedBy: Key.self)
    let name = try box.decodeIfPresent(String.self, forKey: .name)
    let home = try box.decodeIfPresent(String.self, forKey: .in)
    let refuse = { (key: Key) in
      DecodingError.dataCorruptedError(forKey: key, in: box, debugDescription: "Not known here")
    }
    switch try box.decode(String.self, forKey: .does) {
    case "change":
      self = .change(
        .init(
          id: try box.decode(String.self, forKey: .id), name: name,
          home: home.map { .note($0) } ?? (box.contains(.in) ? .outside : nil),
          fields: try box.decodeIfPresent([String: Worth].self, forKey: .fields) ?? [:]))
    case "add":
      let isPlan = try box.decode(String.self, forKey: .kind) == "予定"
      let starts = KeptItem.day(try box.decodeIfPresent(String.self, forKey: .at))
      guard isPlan == (starts?.hasTime == true) else { throw refuse(.at) }
      self = .add(
        .init(
          name: name ?? "", home: home,
          about: try box.decodeIfPresent(String.self, forKey: .about), starts: starts?.date))
    default: throw refuse(.does)
    }
  }
}

extension KeptItem {
  /// Takes in what a script would have of it, apart from where it goes, which has to be done before.
  public mutating func take(_ change: CardEdits.Change) {
    for (field, worth) in change.fields {
      let words = worth.written
      switch field {
      case CardEdits.note: note = words
      case CardEdits.shelf: if filed == nil { shelf = words }
      case CardEdits.kind:
        filed?.kind = words ?? Filed.other
        if filed?.kind == Filed.memo { state = .settled }
      default: filed?.set(field, words, .said)
      }
    }
    if let name = change.name {
      rename(name)
      // Read later, it would get another name.
      if state == .waiting { state = .settled }
    }
  }
  private mutating func rename(_ name: String) {
    if filed?.kind == Filed.memo { text = name; return }
    var new =
      finding
      ?? SharedFinding(
        kind: .other, name: nil, summary: nil, places: [], starts: nil, ends: nil, hours: nil)
    new.name = name
    finding = new
  }

  /// Puts back the words that a change wrote over, unless the person wrote others since. Where it was, and what was
  /// known of it there, is put back before.
  public mutating func giveBack(_ change: CardEdits.Change, from old: KeptItem, wrote: KeptItem) {
    if change.fields[CardEdits.note] != nil, note == wrote.note { note = old.note }
    if change.name != nil, name == wrote.name {
      (finding, text) = (old.finding, old.text)
    }
  }

  /// What the change comes to, for the person to see: only what is not so already. `nameOf` tells what a project is called.
  public func rows(
    _ change: CardEdits.Change, called title: String, _ nameOf: (UUID) -> String?
  ) -> [Block.Changes.Row] {
    var after = self
    switch change.home {
    case .outside?: after.filed = nil
    case .note(let id)?:
      if let project = UUID(uuidString: id), project != filed?.project {
        after.filed = Filed(project: project)
      }
    case nil: break
    }
    let isMoved = after.filed?.project != filed?.project
    after.take(change)
    var rows: [Block.Changes.Row] = []
    let add = { (what: String, was: String?, now: String?) in
      guard was != now else { return }
      let worth = { (words: String?) in words.map { Worth(written: $0) } }
      rows.append(.init(card: change.id, name: title, what: what, was: worth(was), now: worth(now)))
    }
    if change.name != nil { add(Block.Changes.name, name, after.name) }
    if isMoved {
      add(
        Block.Changes.home, (filed?.project).flatMap(nameOf), (after.filed?.project).flatMap(nameOf)
      )
    }
    for field in change.fields.keys.sorted(by: Self.isBefore) {
      switch field {
      case CardEdits.note: add(field, note, after.note)
      case CardEdits.shelf: if after.filed == nil { add(field, shelf, after.shelf) }
      case CardEdits.kind: add(field, filed?.kind, after.filed?.kind)
      default: add(field, filed?.text(field), after.filed?.text(field))
      }
    }
    return rows
  }
  /// As the screens have them, and any others by their names.
  private static func isBefore(_ one: String, _ other: String) -> Bool {
    let order = [CardEdits.kind, CardEdits.shelf] + Filed.names + [CardEdits.note]
    let place = { order.firstIndex(of: $0) ?? order.count }
    return (place(one), one) < (place(other), other)
  }
}

extension Filed {
  /// What was read of it anew, with what the person had said of it.
  public func keeping(_ said: Filed) -> Filed {
    var new = self
    for fact in said.facts where fact.source == .said { new.set(fact.name, fact.text, .said) }
    return new
  }
}

nonisolated extension Worth {
  /// As a fact has it. Nothing for what is to be taken away.
  var written: String? {
    switch self {
    case .words(let words):
      words.contains { !$0.isWhitespace }
        ? words.trimmingCharacters(in: .whitespacesAndNewlines) : nil
    case .number(let number): "\(number)"
    case .money(let amount, let currency): "\(amount) \(currency)"
    case .flag, .card, .list, .parts, .nothing: nil
    }
  }
  init(written words: String) {
    self = Money(words).map { .money($0.amount, $0.currency) } ?? .words(words)
  }
}
