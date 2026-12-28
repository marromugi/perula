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
        // Said in a way this version can't read, it is for nobody else.
        switch card[.onlyFor] {
        case .text(let who): above = [who]
        case .some: above = []
        case nil: above.formUnion(own)
        }
        above.remove(me)
        known[id] = above
      }
    }
    return known
  }

  /// All that everyone who sees this card sees as well. An agent that works on it by itself is given nothing else, so
  /// that it has nothing to give away.
  public func inSight(of id: Card.ID) -> Book.Reading {
    let who = others(id)
    let seen = Set(cards.keys.filter { who.isSubset(of: others($0)) })
    return Book.Reading(self, only: seen) { slot, value, card in
      self.isTold(slot, value, on: card.values, to: who)
    }
  }

  /// A word that points to a card, or is kept under one, tells that there is one. So does how such a word is known.
  func isTold(
    _ slot: Slot, _ value: Value?, on card: [Slot: Value], to who: Set<String>
  ) -> Bool {
    let isKeptUnderACard = slot.field == "shown" || slot.field != "people" && sight[slot.key] != nil
    if isKeptUnderACard, !who.isSubset(of: others(slot.key)) { return false }
    if case .card(let to) = value, !who.isSubset(of: others(to)) { return false }
    guard slot.field == "source" else { return true }
    let of = Slot(written: slot.key)
    return (value == nil || card[of] != nil) && isTold(of, card[of], on: card, to: who)
  }
}

extension Book {
  /// All that this person may know, as changes for their iPhone.
  public func told(to who: String) -> [Change] {
    let now = reading()
    return replica.items.keys.sorted().filter { now.others($0).contains(who) }.flatMap { id in
      let all = replica.items[id] ?? [:]
      let card = Words(all).values
      let words = all.filter {
        // Of what is gone, only that it is.
        if replica.isGone(id) { return $0.key == Replica.gone }
        let (slot, value) = Words.about($0.key, $0.value.text)
        return now.isTold(slot, value, on: card, to: [who])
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
