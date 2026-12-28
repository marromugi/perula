import Together

/// Who sees what, and what they are told.
extension Book.Reading {
  /// Who else sees a card: those of the notes it is in, and those it is shown to by itself.
  public func others(_ id: Card.ID) -> Set<String> { sight[id] ?? [] }

  static func sight(
    _ cards: [Card.ID: Card], _ homes: [Card.ID: Card.ID], but me: String
  ) -> [Card.ID: Set<String>] {
    var known: [Card.ID: Set<String>] = [:]
    for start in cards.keys {
      var (way, at): ([Card.ID], Card.ID?) = ([], start)
      while let id = at, known[id] == nil { (way, at) = (way + [id], homes[id]) }
      var above = at.flatMap { known[$0] } ?? []
      for id in way.reversed() {
        guard let card = cards[id] else { continue }
        let own = card.all("people").filter { $0.value == .flag(true) }.keys
        if case .text(let who) = card[.onlyFor] { above = [who] } else { above.formUnion(own) }
        above.remove(me)
        known[id] = above
      }
    }
    return known
  }

  /// All that everyone who sees this card sees as well. An agent that works on it by itself is given nothing else, so
  /// that it has nothing to give away.
  public func inSight(of id: Card.ID) -> Book.Reading {
    let who = others(self.id(of: id))
    let seen = Set(cards.keys.filter { who.isSubset(of: others($0)) })
    return Book.Reading(self, only: seen) { slot, value in self.isTold(slot, value, to: who) }
  }

  /// A word that points to a card, or to a note it is shown in, tells that there is one.
  private func isTold(_ slot: Slot, _ value: Value?, to who: Set<String>) -> Bool {
    if slot.field == "source" { return isTold(Slot(written: slot.key), nil, to: who) }
    if slot.field == "shown", !who.isSubset(of: others(slot.key)) { return false }
    if case .card(let to) = value { return who.isSubset(of: others(to)) }
    return true
  }
  func isTold(_ written: String, _ text: String?, to who: String) -> Bool {
    let (slot, value) = Words.about(written, text)
    return isTold(slot, value, to: [who])
  }
}

extension Book {
  /// All that this person may know, as changes for their iPhone.
  public func told(to who: String) -> [Change] {
    let now = reading()
    return replica.items.keys.sorted().filter { now.others($0).contains(who) }.flatMap { id in
      let words = (replica.items[id] ?? [:]).filter {
        // Of what is gone, only that it is.
        replica.isGone(id) ? $0.key == Replica.gone : now.isTold($0.key, $0.value.text, to: who)
      }
      return Dictionary(grouping: words) { $0.value.stamp }.sorted { $0.key < $1.key }.map {
        stamp, words in
        Change(
          item: id, fields: Dictionary(uniqueKeysWithValues: words.map { ($0.key, $0.value.text) }),
          stamp: stamp, at: words[0].value.at)
      }
    }
  }
}
