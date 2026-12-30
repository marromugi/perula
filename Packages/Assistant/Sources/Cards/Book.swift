import Foundation
import Together

/// Anything the person keeps. A note is a card that others are in.
public struct Card: Equatable, Identifiable, Sendable {
  public typealias ID = String
  public let id: ID
  public var values: [Slot: Value]

  public subscript(slot: Slot) -> Value? { values[slot] }
  public subscript(field: String) -> Value? { values[Slot(field)] }
  public var name: String? { if case .text(let name) = self[.name] { name } else { nil } }
  /// Every value of a field that holds several, by key.
  public func all(_ field: String) -> [String: Value] {
    Dictionary(
      uniqueKeysWithValues: values.filter { $0.key.field == field }.map { ($0.key.key, $0.value) })
  }
}

/// All the cards, as this iPhone knows them. In whatever order changes come in, every iPhone ends up with the same.
public struct Book: Codable, Equatable, Sendable {
  public private(set) var replica: Replica
  /// What the words of each card come to, those that are gone among them. To work it out again for all of them each
  /// time takes too long once there are thousands.
  private var known: [Card.ID: Words]
  var me: String { replica.me }

  public init(me: String = freshID()) { self.init(Replica(me: me)) }
  /// As it was written down.
  public init(_ replica: Replica) {
    (self.replica, known) = (replica, replica.items.mapValues(Words.init))
  }
  private enum CodingKeys: CodingKey { case replica }
  public init(from decoder: any Decoder) throws {
    let box = try decoder.container(keyedBy: CodingKeys.self)
    self.init(try box.decode(Replica.self, forKey: .replica))
  }
  public static func == (a: Book, b: Book) -> Bool { a.replica == b.replica }

  mutating func say(_ id: Card.ID, _ fields: [String: String?], at: Date) -> Change? {
    let change = replica.set(id, fields, at: at)
    if change != nil { known[id] = replica.items[id].map(Words.init) }
    return change
  }

  // MARK: Changing

  // What a person does to a card is done to all that turned out to be the same as it, and a pointer that was left out
  // for closing a circle never comes to life by itself. The changes are for the others to hear.

  /// Nothing where a slot is emptied. A home inside the card itself is not taken.
  @discardableResult
  public mutating func set(_ id: Card.ID, _ values: [Slot: Value?], at: Date = .now) -> [Change] {
    var values = values
    // Whoever shows a card to someone sees it as well, and the other's iPhone has to know.
    if values.contains(where: { $0.key.field == "people" && $0.value == .flag(true) }),
      values[.person(me)] == nil
    {
      values[.person(me)] = .flag(true)
    }
    guard replica.items[id] != nil, values.keys.contains(where: \.isAboutSight) || hasSames else {
      return write(id, values, at)
    }
    let old = reading()
    let card = old.id(of: id)
    if case .card(let to)?? = values[.home], old.isIn(to, card) { values[.home] = nil }
    // Two that are the same stay in sight of the same people.
    let forAll = values.filter { $0.value == nil || $0.key.isAboutSight }
    var changes = write(card, values, at)
    for other in old.same(as: card) where other != card { changes += write(other, forAll, at) }
    return changes + settle(old, [card], at)
  }
  @discardableResult
  public mutating func set(_ column: Column, in note: Card.ID, at: Date = .now) -> [Change] {
    set(note, column.written, at: at)
  }
  @discardableResult
  public mutating func remove(_ id: Card.ID, at: Date = .now) -> [Change] {
    let old = reading()
    let all = old.same(as: old.id(of: id))
    let changes = all.compactMap { say($0, [Replica.gone: "1"], at: at) }
    return changes + settle(old, Set(all), at)
  }
  /// The one is the same as the other. What both say is taken from the other. Not when more people see one of them:
  /// what is written on what looks like the private one would be told.
  @discardableResult
  public mutating func join(_ id: Card.ID, with other: Card.ID, at: Date = .now) -> [Change] {
    let old = reading()
    let (from, to) = (old.id(of: id), old.id(of: other))
    guard from != to, old.cards[from] != nil, old.cards[to] != nil,
      old.others(from) == old.others(to)
    else { return [] }
    let touched = Set([from, to] + old.cards(in: from).map(\.id) + old.cards(in: to).map(\.id))
    return write(from, [.same: .card(to)], at) + settle(old, touched, at)
  }
  /// All that were joined into this card stand on their own again.
  @discardableResult
  public mutating func separate(_ id: Card.ID, at: Date = .now) -> [Change] {
    let old = reading()
    let all = old.same(as: old.id(of: id))
    let changes = all.flatMap { write($0, [.same: nil], at) }
    return changes + settle(old, Set(all + old.cards(in: id).map(\.id)), at)
  }

  private var hasSames: Bool {
    replica.items.values.contains { $0[Slot.same.written]?.text != nil }
  }

  private mutating func write(_ id: Card.ID, _ values: [Slot: Value?], _ at: Date) -> [Change] {
    let guesses = replica.items[id].map { Words.byAgents(in: $0) } ?? [:]
    let fields = values.map { slot, value in
      // To empty what an agent put in is to say something where nobody had.
      (slot.written, value?.written ?? (guesses[slot] == nil ? nil : Words.empty))
    }
    let change = say(id, Dictionary(uniqueKeysWithValues: fields), at: at)
    return change.map { [$0] } ?? []
  }
  /// Tells the cards nobody touched to stay where they were.
  private mutating func settle(_ old: Reading, _ touched: Set<Card.ID>, _ at: Date) -> [Change] {
    let now = reading()
    let moved = old.cards.keys.sorted().filter { id in
      guard !touched.contains(id), now.cards[id] != nil else { return false }
      let home = old.home(of: id)
      return now.home(of: id) != home && home.map { now.cards[$0] != nil } ?? true
    }
    return moved.flatMap { write($0, [.home: old.home(of: $0).map { .card($0) }], at) }
  }

  public mutating func take(_ change: Change) {
    replica.take(change)
    known[change.item] = replica.items[change.item].map(Words.init)
  }
  /// What was changed together is taken together, so that nobody sees half of it.
  public mutating func take(_ changes: [Change]) { for change in changes { take(change) } }

  /// Says here what became of the same cards between two books made in the same way. What neither tells of stays as it
  /// is. A card that is not in the new one is gone, but for those said to be kept as they are here.
  public mutating func follow(
    _ old: Book, to new: Book, keeping isKept: (Card) -> Bool = { _ in false }, at: Date = .now
  ) -> [Change] {
    var changes: [Change] = []
    for id in new.replica.items.keys.sorted() {
      let (was, now) = (old.replica.fields(id), new.replica.fields(id))
      var fields: [String: String?] = [:]
      if replica.items[id] == nil || replica.isGone(id) {
        // One that comes back is as it is now, and not as it was before it went.
        for field in replica.fields(id).keys { fields[field] = .some(nil) }
        for (field, text) in now { fields[field] = text }
      } else {
        for (field, text) in now where was[field] != text { fields[field] = text }
        for field in was.keys where now[field] == nil { fields[field] = .some(nil) }
      }
      if !fields.isEmpty, let change = say(id, fields, at: at) { changes.append(change) }
    }
    for id in old.replica.items.keys.sorted() where new.replica.items[id] == nil {
      guard let card = own(id), !isKept(card),
        let change = say(id, [Replica.gone: "1"], at: at)
      else { continue }
      changes.append(change)
    }
    return changes
  }

  /// Brings back what was removed.
  @discardableResult
  mutating func restore(_ id: Card.ID, _ fields: [String: String?], at: Date) -> [Change] {
    say(id, fields, at: at).map { [$0] } ?? []
  }

  // MARK: Reading

  /// One card by itself, as its own words have it. Nothing when it is gone or never was.
  public func own(_ id: Card.ID) -> Card? {
    guard !replica.isGone(id), let words = known[id] else { return nil }
    return Card(id: id, values: words.values)
  }

  public func reading() -> Reading { Reading(replica, known) }

  /// The cards at one moment, with who is in whom worked out once.
  public struct Reading: Sendable {
    public let cards: [Card.ID: Card]
    let homes: [Card.ID: Card.ID]
    let sames: [Card.ID: Card.ID]
    let inside: [Card.ID: [Card.ID]]
    /// Who else sees each card.
    let sight: [Card.ID: Set<String>]

    init(_ replica: Replica, _ known: [Card.ID: Words]) {
      var cards: [Card.ID: Card] = [:]
      var words: [Card.ID: Words] = [:]
      for id in replica.items.keys where !replica.isGone(id) {
        words[id] = known[id]
        cards[id] = Card(id: id, values: known[id]?.values ?? [:])
      }
      // Those who saw a card that is gone are told so.
      var sight = Self.sight(cards, Self.forest(.home, words, cards) { $0 }, but: replica.me)
      let gone = known.filter { replica.isGone($0.key) }
      if !gone.isEmpty {
        let all = words.merging(gone) { here, _ in here }
        let whole = Dictionary(
          uniqueKeysWithValues: all.map { ($0, Card(id: $0, values: $1.values)) })
        let before = Self.sight(
          whole, Self.forest(.home, all, whole) { $0 }, but: replica.me)
        for id in gone.keys { sight[id] = before[id] }
      }
      let sames = Self.forest(
        .same, words,
        cards.filter { id, card in
          guard case .card(let to) = card[.same] else { return true }
          return sight[id] == sight[to]
        }, among: cards
      ) { $0 }
      let first = { (id: Card.ID) in Self.end(of: id, sames) }
      // What only the other of two that are the same knows is not lost.
      for id in sames.keys.sorted() {
        guard let more = words[id] else { continue }
        words[first(id)]?.add(more)
      }
      for id in Set(sames.keys.map(first)) { cards[id]?.values = words[id]?.values ?? [:] }
      // Two that are the same are in one place, which is worked out like all else they say.
      let homes = Self.forest(
        .home, words, cards.filter { sames[$0.key] == nil }, among: cards, first)
      var inside: [Card.ID: Set<Card.ID>] = [:]
      for (id, card) in cards where sames[id] == nil {
        if let home = homes[id] { inside[home, default: []].insert(id) }
        for note in card.all("shown").keys { inside[first(note), default: []].insert(id) }
      }
      for id in sames.keys { cards[id] = nil }
      (self.cards, self.homes, self.sames, self.sight) = (cards, homes, sames, sight)
      self.inside = inside.mapValues { $0.sorted() }
    }

    /// Some of the cards, without the words that tell of any other.
    init(_ all: Reading, only seen: Set<Card.ID>, _ isTold: (Slot, Value?, Card) -> Bool) {
      cards = all.cards.filter { seen.contains($0.key) }.mapValues { card in
        Card(id: card.id, values: card.values.filter { isTold($0.key, $0.value, card) })
      }
      homes = all.homes.filter { seen.contains($0.key) && seen.contains($0.value) }
      sames = all.sames.filter { seen.contains(all.id(of: $0.key)) }
      inside = all.inside.filter { seen.contains($0.key) }.mapValues { $0.filter(seen.contains) }
      sight = all.sight.filter { seen.contains(all.id(of: $0.key)) }
    }

    /// Follows the pointers from the oldest on. One that would close a circle is left out, as is one to a card that is
    /// gone, so that every card can be reached.
    private static func forest(
      _ slot: Slot, _ words: [Card.ID: Words], _ cards: [Card.ID: Card],
      among all: [Card.ID: Card]? = nil,
      _ first: (Card.ID) -> Card.ID
    ) -> [Card.ID: Card.ID] {
      var parents: [Card.ID: Card.ID] = [:]
      let pointers = cards.values.compactMap { card -> (Stamp, Card.ID, Card.ID)? in
        guard let word = words[card.id]?[slot], case .card(let to) = word.value,
          (all ?? cards)[to] != nil
        else { return nil }
        return (word.stamp, first(card.id), first(to))
      }
      for (_, from, to) in pointers.sorted(by: { ($0.0, $0.1) < ($1.0, $1.1) })
      where !sequence(first: to, next: { parents[$0] }).contains(from) { parents[from] = to }
      return parents
    }
    private static func end(of id: Card.ID, _ parents: [Card.ID: Card.ID]) -> Card.ID {
      var id = id
      while let next = parents[id] { id = next }
      return id
    }

    /// The card, or the one it turned out to be the same as.
    public func card(_ id: Card.ID) -> Card? { cards[self.id(of: id)] }
    func id(of id: Card.ID) -> Card.ID { Self.end(of: id, sames) }
    func same(as id: Card.ID) -> [Card.ID] {
      [id] + sames.keys.filter { self.id(of: $0) == id }.sorted()
    }
    /// Whether a card is another, or in it however deep.
    func isIn(_ id: Card.ID, _ other: Card.ID) -> Bool {
      sequence(first: self.id(of: id), next: { homes[$0] }).contains(other)
    }
    public func home(of id: Card.ID) -> Card.ID? { homes[Self.end(of: id, sames)] }

    /// What is in a note or shown there, in its order. `deep` takes in what is in the notes in it.
    public func cards(in note: Card.ID, deep: Bool = false) -> [Card] {
      let note = Self.end(of: note, sames)
      var (found, seen, next): ([Card], Set<Card.ID>, [Card.ID]) = ([], [note], [note])
      while let id = next.popLast() {
        let here = (inside[id] ?? []).filter { seen.insert($0).inserted }.compactMap { cards[$0] }
        found += here.sorted { order(of: $0, in: id) < order(of: $1, in: id) }
        if deep { next += here.map(\.id).reversed() }
      }
      return found
    }
    private func order(of card: Card, in note: Card.ID) -> (Decimal, String) {
      let value =
        homes[card.id] == note
        ? card["order"]
        : card.all("shown").filter { Self.end(of: $0.key, sames) == note }
          .min { $0.key < $1.key }?.value
      if case .number(let order, _) = value { return (order, card.id) }
      return (.greatestFiniteMagnitude, card.id)
    }

    /// The cards that point to this one, and the field they do it in.
    public func pointing(at id: Card.ID) -> [(card: Card, field: String)] {
      let id = Self.end(of: id, sames)
      return cards.values.sorted { $0.id < $1.id }.flatMap { card in
        card.values.filter { $0.key != .home && $0.key != .same }.compactMap { slot, value in
          if case .card(let to) = value, Self.end(of: to, sames) == id { slot.field } else { nil }
        }.sorted().map { (card, $0) }
      }
    }

    /// The columns a card in this note can have, those of the notes around it first.
    public func columns(in note: Card.ID) -> [Column] {
      var (all, at): ([Column], Card.ID?) = ([], Self.end(of: note, sames))
      while let id = at {
        let here = cards[id].map { note in
          note.all("column.name").keys.sorted().compactMap { Column(id: $0, on: note) }
            .sorted { ($0.order, $0.id) < ($1.order, $1.id) }
        }
        (all, at) = ((here ?? []) + all, homes[id])
      }
      return all
    }

    /// One sum for each unit or currency.
    public func total(_ field: String, of cards: [Card]) -> [String: Decimal] {
      var sums: [String: Decimal] = [:]
      for card in cards {
        switch card[field] {
        case .money(let amount, let currency): sums[currency, default: 0] += amount
        case .number(let number, let unit): sums[unit ?? "", default: 0] += number
        default: break
        }
      }
      return sums
    }
  }
}
