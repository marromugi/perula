import Foundation
import Together

/// What cards point to and are not cards themselves: the labels, the people and the templates. Changes to it come
/// together on every iPhone as those of cards do.
public struct Catalog: Codable, Equatable, Sendable {
  public private(set) var replica: Replica

  public init(me: String = freshID()) { replica = Replica(me: me) }
  /// As it was written down.
  public init(_ replica: Replica) { self.replica = replica }

  @discardableResult
  public mutating func set(_ label: CardLabel, at: Date = .now) -> [Change] { write(label, at) }
  @discardableResult
  public mutating func set(_ person: Person, at: Date = .now) -> [Change] { write(person, at) }
  @discardableResult
  public mutating func set(_ template: CardTemplate, at: Date = .now) -> [Change] {
    write(template, at)
  }

  /// The one turned out to be the other. No card is written again. Not when they hold different kinds of value, or
  /// when each is a user of their own.
  @discardableResult
  public mutating func merge(_ id: String, into other: String, at: Date = .now) -> [Change] {
    let now = reading()
    let (from, to) = (now.id(of: id), now.id(of: other))
    guard from != to else { return [] }
    if let a = now.labels[from], let b = now.labels[to] {
      guard a.kind == b.kind else { return [] }
    } else if let a = now.people[from], let b = now.people[to] {
      guard a.user == nil || b.user == nil else { return [] }
    } else {
      return []
    }
    return replica.set(from, [Slot.same.written: Value.text(to).written], at: at).map { [$0] } ?? []
  }

  /// It is not the other after all.
  @discardableResult
  public mutating func separate(_ id: String, at: Date = .now) -> [Change] {
    replica.set(id, [Slot.same.written: nil], at: at).map { [$0] } ?? []
  }
  /// Says here what became of the same things between two catalogs made in the same way. What is no longer spoken of
  /// stays, for the cards that may still point to it, and so does what was merged.
  public mutating func follow(_ old: Catalog, to new: Catalog, at: Date = .now) -> [Change] {
    new.replica.items.keys.sorted().flatMap { id in
      let (was, now) = (old.replica.fields(id), new.replica.fields(id))
      // Known here and new only to the two: whatever was made of it since is not written over.
      if was.isEmpty, replica.items[id] != nil { return [Change]() }
      var fields: [String: String?] = [:]
      for (field, text) in now where replica.items[id] == nil || was[field] != text {
        fields[field] = text
      }
      for field in was.keys where now[field] == nil { fields[field] = .some(nil) }
      fields[Slot.same.written] = nil
      return replica.set(id, fields, at: at).map { [$0] } ?? []
    }
  }

  public mutating func take(_ changes: [Change]) { for change in changes { replica.take(change) } }

  private mutating func write<Thing: Listed>(_ thing: Thing, _ at: Date) -> [Change] {
    let old = Self.values(replica, thing.id)
    var fields: [String: String?] = [Self.what: Thing.what]
    // Only what this version can write is taken out. The rest is a newer one's.
    if let known = Thing(id: thing.id, old) {
      for slot in known.written.keys { fields[slot.written] = .some(nil) }
    }
    for (slot, value) in thing.written { fields[slot.written] = value.written }
    return replica.set(thing.id, fields, at: at).map { [$0] } ?? []
  }

  mutating func restore(_ id: String, _ fields: [String: String?], at: Date) -> [Change] {
    replica.set(id, fields, at: at).map { [$0] } ?? []
  }

  private static let what = "what"
  private static func values(_ replica: Replica, _ id: String) -> [Slot: Value] {
    Dictionary(
      replica.fields(id).filter { $0.key != what }.map {
        (Slot(written: $0.key), Value(written: $0.value))
      }, uniquingKeysWith: { a, b in a.written < b.written ? a : b })
  }

  public func reading() -> Reading { Reading(replica) }

  public struct Reading: Sendable {
    /// Those that were not merged into another.
    public let labels: [CardLabel.ID: CardLabel]
    public let people: [Person.ID: Person]
    public let templates: [CardTemplate.ID: CardTemplate]
    private let sames: [String: String]
    /// What each is called by itself, those that were merged into another among them.
    private let names: [String: String]

    fileprivate init(_ replica: Replica) {
      var (labels, people): ([CardLabel.ID: CardLabel], [Person.ID: Person]) = ([:], [:])
      var templates: [CardTemplate.ID: CardTemplate] = [:]
      var pointers: [String: String] = [:]
      for id in replica.items.keys {
        let values = Catalog.values(replica, id)
        switch replica.text(id, Catalog.what) {
        case CardLabel.what: labels[id] = CardLabel(id: id, values)
        case Person.what: people[id] = Person(id: id, values)
        case CardTemplate.what: templates[id] = CardTemplate(id: id, values)
        default: continue
        }
        pointers[id] = values[.same]?.words
      }
      // Each merged into the other while neither heard: the first of the circle stands for all of it.
      var sames: [String: String] = [:]
      for id in pointers.keys {
        var way = [id]
        while let last = way.last, let next = pointers[last] {
          if let start = way.firstIndex(of: next) {
            way = [way[start...].min() ?? next]
            break
          }
          way.append(next)
        }
        // One that points to what has not been heard of yet stands on its own until then.
        let end = way.last { labels[$0] != nil || people[$0] != nil }
        if let end, end != id { sames[id] = end }
      }
      everyone = people.mapValues(\.name)
      let names = labels.mapValues(\.name).merging(everyone) { a, _ in a }
      for (id, end) in sames.sorted(by: { $0.key < $1.key }) {
        if let old = labels[id] {
          labels[end]?.otherNames.formUnion(old.otherNames.union([old.name]))
        }
        if let old = people[id] {
          people[end]?.otherNames.formUnion(old.otherNames.union([old.name]))
          if old.isMe { people[end]?.isMe = true }
          if people[end]?.user == nil { people[end]?.user = old.user }
        }
      }
      for id in sames.keys { (labels[id], people[id]) = (nil, nil) }
      (self.labels, self.people, self.templates) = (labels, people, templates)
      (self.sames, self.names) = (sames, names)
    }

    /// What everyone is called by themselves, those who were merged into another among them.
    public let everyone: [Person.ID: String]

    func id(of id: String) -> String { sames[id] ?? id }
    /// What it was called before it was merged into another.
    public func ownName(of id: String) -> String? { names[id] }
    public func label(_ id: CardLabel.ID) -> CardLabel? { labels[self.id(of: id)] }
    public func person(_ id: Person.ID) -> Person? { people[self.id(of: id)] }

    /// Every label that goes by a name, so that whoever writes takes one that is there already.
    public func labels(named name: String) -> [CardLabel] {
      labels.values.filter { Self.goes($0.name, $0.otherNames, by: name) }.sorted { $0.id < $1.id }
    }
    /// Everyone who goes by a name. Where there are several, the person is asked who it is.
    public func people(named name: String) -> [Person] {
      people.values.filter { !$0.isHidden && Self.goes($0.name, $0.otherNames, by: name) }
        .sorted { $0.id < $1.id }
    }
    private static func goes(_ name: String, _ others: Set<String>, by words: String) -> Bool {
      others.union([name]).contains { plain($0) == plain(words) }
    }
    /// Without what people write one way or another: width, case, and spaces around it.
    private static func plain(_ words: String) -> String {
      words.precomposedStringWithCompatibilityMapping.lowercased()
        .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The values a card has under a label, also under those that were merged into it.
    public func values(of label: CardLabel.ID, on card: Card) -> [Slot: Value] {
      let label = id(of: label)
      return card.values.filter { id(of: $0.key.field) == label }
    }
  }
}
