import Foundation
import Together

/// What an agent may do when nobody asked. What a person asked for is theirs, and goes through `set`.
extension Book {
  /// Fills what nobody spoke of. `read` is what it was worked out from. Nothing is filled where someone sees it who does
  /// not see all that was read, nor does an agent bring a card before more people: that is for the person to say.
  @discardableResult
  public mutating func fill(
    _ id: Card.ID, _ values: [Slot: Value], from read: [Card.ID] = [], at: Date = .now
  ) -> [Change] {
    guard !replica.isGone(id) else { return [] }
    let now = reading()
    var seenBy = now.others(id)
    if case .card(let home) = values[.home] {
      let there = now.others(home)
      guard now.cards[now.id(of: id)] == nil || there.isSubset(of: seenBy) else { return [] }
      seenBy.formUnion(there)
    }
    guard read.allSatisfy({ seenBy.isSubset(of: now.others($0)) }) else { return [] }
    let basis = read.compactMap { replica.items[$0].flatMap(Words.last) }.max()
    // Only a person says that two are the same, and who sees what.
    let fields = values.filter { $0.key == .home || $0.key != .same && !$0.key.isAboutSight }.map {
      slot, value in
      Words.byAgent(of: me, slot, value, basis: basis ?? Stamp(count: 0, by: ""))
    }
    let told = Dictionary(uniqueKeysWithValues: fields.map { ($0.0, Optional($0.1)) })
    return replica.set(id, told, at: at).map { [$0] } ?? []
  }

  /// The card that a routine puts in for a day. Whoever's agent does it, it is the same card.
  public static func id(of routine: Card.ID, on day: String) -> Card.ID { "\(routine)@\(day)" }

  /// All the changes, or none when what was read is no longer so and has to be read again.
  public mutating func set(
    _ all: [(id: Card.ID, values: [Slot: Value?])], ifStill read: [Card.ID], in seen: Reading,
    at: Date = .now
  ) -> [Change]? {
    let now = reading()
    guard
      read.allSatisfy({
        now.card($0) == seen.card($0)
          && now.cards(in: $0, deep: true) == seen.cards(in: $0, deep: true)
      })
    else { return nil }
    return all.flatMap { set($0.id, $0.values, at: at) }
  }
}

extension Change {
  /// Agents answer to people. One that answered to this would be answering to an agent.
  public var isByAgent: Bool { Words.isByAgent(self) }
}
