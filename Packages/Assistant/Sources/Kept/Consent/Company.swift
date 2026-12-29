import Cards
import Foundation

extension TogetherFile {
  /// The cards that every one of `people` can see already. In a conversation with them, all of them read the answer, so
  /// the agent is told of these alone.
  public func cards(
    seenBy people: Set<Companion.ID>, items: [KeptItem], entries: [Entry], arrivals: [Arrival]
  ) -> Set<Card.ID> {
    guard !people.isEmpty else { return [] }
    let isAll = { (seers: [Companion.ID]) in people.isSubset(of: seers) }
    var all: Set<UUID> = []
    for home in Set(spaces.map(\.project)) where isAll(shown(home).map(\.companion)) {
      all.insert(home)
    }
    for item in items {
      // What it goes by here may be words the others were never shown.
      guard let home = item.filed?.project, item.name == item.shownName,
        isAll(seers(of: item.id, in: home))
      else { continue }
      all.formUnion([item.id] + item.shops.map(\.id))
    }
    for entry in entries where isAll(seers(of: entry.id, in: entry.notebook)) {
      all.insert(entry.id)
    }
    for arrival in arrivals {
      guard let home = arrival.project,
        isAll(seers(ofPlan: arrival.id, for: arrival.kept, in: home))
      else { continue }
      all.insert(arrival.id)
    }
    return Set(all.map(\.uuidString))
  }
}
