import Foundation

extension [Arrival] {
  /// Those whose plan is no longer on the calendar. `isThere` tells whether an identifier still is.
  ///
  /// A sync can change the identifier of a plan, so one of the same name around that day may still be it, unless it is
  /// known to be the plan of another.
  public func deletedPlans(
    isThere: (String) -> Bool, between: (Date, Date) -> [(id: String, title: String)]
  ) -> Set<UUID> {
    let month: TimeInterval = 30 * 24 * 3600
    let known = Set(compactMap(\.event))
    return Set(
      filter { arrival in
        guard arrival.answer == nil, let id = arrival.event, let starts = arrival.starts,
          !isThere(id)
        else { return false }
        return !between(starts.addingTimeInterval(-month), starts.addingTimeInterval(month))
          .contains { $0.title == arrival.title && !known.contains($0.id) }
      }.map(\.id))
  }
}
