import Foundation
import Together

/// What an agent may do when nobody asked. What a person asked for is theirs, and goes through `set`.
extension Book {
  /// Fills what nobody spoke of. `read` is what it was worked out from. Nothing is filled where someone sees it who does
  /// not see all that was read, nor does an agent bring a card before more people or move another: that is for the
  /// person to say.
  @discardableResult
  public mutating func fill(
    _ id: Card.ID, _ values: [Slot: Value], from read: [Card.ID] = [], at: Date = .now
  ) -> [Change] {
    let now = reading()
    let card = now.id(of: id)
    guard !replica.isGone(card) else { return [] }
    let basis =
      read.flatMap { now.same(as: now.id(of: $0)) }
      .compactMap { replica.items[$0].flatMap(Words.last) }.max() ?? Stamp(count: 0, by: "")
    // Only a person says that two are the same, and who sees what.
    let spoken = now.same(as: card).compactMap { replica.items[$0].map(Words.init) }
    let fields = values.filter { slot, value in
      guard !spoken.contains(where: { $0.isSpokenOf(slot) }) else { return false }
      guard slot == .home else { return slot != .same && !slot.isAboutSight }
      if case .card(let to) = value { return !now.isIn(to, card) }
      return false
    }.map { Words.byAgent(of: me, $0, $1, basis: basis) }
    var next = self
    let told = Dictionary(uniqueKeysWithValues: fields.map { ($0.0, Optional($0.1)) })
    guard let change = next.replica.set(card, told, at: at) else { return [] }
    let then = next.reading()
    let seenBy = now.others(card).union(then.others(card))
    guard read.allSatisfy({ seenBy.isSubset(of: now.others($0)) }),
      now.sight.allSatisfy({ then.others($0.key).isSubset(of: $0.value) }),
      now.cards.keys.allSatisfy({ other in
        let home = then.home(of: other)
        return other == card || home == now.home(of: other)
          || home == card && now.cards[card] == nil
      })
    else { return [] }
    self = next
    return [change]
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
