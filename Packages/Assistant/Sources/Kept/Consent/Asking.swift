import Cards
import Foundation

extension CardEdits {
  /// The projects that others see any of it in: where a thing is, for they lose sight of it, and where it goes.
  /// `homeOf` tells where one is now. What is hidden from them stays hidden where it goes.
  public func seenIn(
    homeOf: (Card.ID) -> UUID?, isHidden: (Card.ID) -> Bool, isSeen: (UUID) -> Bool
  ) -> Set<UUID> {
    var all: Set<UUID> = []
    for change in changes where !isHidden(change.id) {
      if let home = homeOf(change.id) { all.insert(home) }
      if case .note(let id)? = change.home, let home = UUID(uuidString: id) { all.insert(home) }
    }
    all.formUnion(arrangements.filter { !isHidden($0.id) }.compactMap { homeOf($0.id) })
    all.formUnion((additions.map(\.home) + things.map(\.home)).compactMap { $0.flatMap(UUID.init) })
    all.formUnion(writings.filter { !isHidden($0.id) }.compactMap { homeOf($0.id) })
    for rework in reworks where !isHidden(rework.id) {
      if case .addRecord(let home, _) = rework.deed {
        all.formUnion([UUID(uuidString: home)].compactMap(\.self))
      }
      if let home = homeOf(rework.id) { all.insert(home) }
    }
    return all.filter(isSeen)
  }
  /// Whether the person has to say so first: for their calendar, for what others see, and for anything taken away.
  public func needsWord(seenIn projects: Set<UUID>, isPlan: (Card.ID) -> Bool) -> Bool {
    !projects.isEmpty || reworks.contains { $0.deed == .remove }
      || changes.contains { $0.fields[Self.note].map { $0.written == nil } ?? false }
      || writings.contains { !$0.gone.isEmpty }
      || additions.contains { $0.starts != nil }
      || arrangements.contains { $0.isRemoved || $0.starts != nil || isPlan($0.id) }
  }
}
