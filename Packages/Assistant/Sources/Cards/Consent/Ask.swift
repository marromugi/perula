/// Why a change waits until the person says so. All else is done at once, and can be taken back.
public enum Ask: Hashable, CaseIterable, Sendable {
  /// It stands in the calendar.
  case plan
  /// Something is taken away.
  case removes
  /// Someone else sees it.
  case seen
  /// Someone comes to see more than before.
  case showsMore
}

extension Ask {
  static func reasons(
    _ touched: Set<Card.ID>, _ old: Book.Reading, _ new: Book.Reading, isPlan: (Card) -> Bool
  ) -> Set<Ask> {
    var asks: Set<Ask> = []
    for id in touched {
      let (was, card) = (old.card(id), new.card(id))
      if was != nil, card == nil { asks.insert(.removes) }
      if [was, card].compactMap(\.self).contains(where: isPlan) { asks.insert(.plan) }
      if !old.others(id).union(new.others(id)).isEmpty { asks.insert(.seen) }
    }
    // Moving a pocket brings what is in it before others too, though nothing on those cards changed.
    for id in new.cards.keys where old.card(id) != nil {
      if !new.others(id).isSubset(of: old.others(id)) { asks.insert(.showsMore) }
    }
    return asks
  }
}
