import Cards
import Foundation

extension Block.Changes {
  /// All that is to become of one card, which the person says yes or no to as a whole.
  public struct Asked: Equatable, Sendable, Identifiable {
    /// What a yes does, which the question and the button say.
    public enum Aim: Equatable, Sendable {
      case plan, todo, make, add, move, change, removePlan, removeTodo, remove, removeMemos
      public var isRemoval: Bool {
        switch self {
        case .removePlan, .removeTodo, .remove, .removeMemos: true
        case .plan, .todo, .make, .add, .move, .change: false
        }
      }
    }
    public let id: Card.ID
    public internal(set) var rows: [Row]

    public var aim: Aim {
      let whats = Set(rows.map(\.what))
      if whats.contains(Block.Changes.removed) {
        return rows.contains { $0.was != nil } ? .removePlan : .removeTodo
      }
      if !whats.isDisjoint(with: [Block.Changes.removedThing, Block.Changes.removedRecord]) {
        return .remove
      }
      if whats.contains(Block.Changes.plan) { return .plan }
      if whats.contains(Block.Changes.todo) { return .todo }
      if whats.contains(Block.Changes.pocket) { return .make }
      if !whats.isDisjoint(with: [Block.Changes.thing, Block.Changes.record]) { return .add }
      return switch whats {
      case [Block.Changes.starts]: .move
      case [Block.Changes.article]: .add
      case [Block.Changes.memosGone]: .removeMemos
      default: .change
      }
    }
    /// When it is, or was where it is taken away.
    public var when: (was: Worth?, now: Worth?)? {
      rows.first {
        [Block.Changes.plan, Block.Changes.starts].contains($0.what)
          || $0.what == Block.Changes.removed && $0.was != nil
      }.map { ($0.was, $0.now) }
    }
    /// Whether the calendar is what changes.
    public var isOfCalendar: Bool { when != nil }
  }

  /// One for each card, in the order they came.
  public static func asked(_ rows: [Row]) -> [Asked] {
    rows.reduce(into: []) { all, row in
      if let index = all.firstIndex(where: { $0.id == row.card }) {
        all[index].rows.append(row)
      } else {
        all.append(Asked(id: row.card, rows: [row]))
      }
    }
  }
}

extension CardEdits {
  /// Those cards, and what can't be without them: what was to go into a pocket that is not made then, and what was
  /// to be written on a card that is not there.
  public func bound(to cards: Set<Card.ID>) -> Set<Card.ID> {
    var all = cards
    func add(_ id: Card.ID) { all.formUnion([id, made[id]?.uuidString].compactMap(\.self)) }
    cards.forEach(add)
    for thing in things where thing.home.map(all.contains) == true { add(thing.id) }
    for addition in additions where addition.home.map(all.contains) == true { add(addition.id) }
    for rework in reworks {
      if case .addRecord(let home, _) = rework.deed, all.contains(home) { add(rework.id) }
    }
    for change in changes {
      if case .note(let home)? = change.home, all.contains(home) { add(change.id) }
    }
    return all
  }
  /// All but what the person said no to.
  public func without(_ cards: Set<Card.ID>) -> CardEdits {
    let gone = bound(to: cards)
    var left = self
    left.changes.removeAll { gone.contains($0.id) }
    left.additions.removeAll { gone.contains($0.id) }
    left.arrangements.removeAll { gone.contains($0.id) }
    left.things.removeAll { gone.contains($0.id) }
    left.reworks.removeAll { gone.contains($0.id) }
    left.layings.removeAll { gone.contains($0.id) }
    left.dressings.removeAll { gone.contains($0.id) }
    left.tallyings.removeAll { gone.contains($0.id) }
    left.writings.removeAll { gone.contains($0.id) }
    left.made = left.made.filter { !gone.contains($0.key) }
    return left
  }
}
