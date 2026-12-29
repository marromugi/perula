import Assistant

extension KeptItem {
  /// Makes it what the person says it is. `name` is nothing when they left it as it was.
  public mutating func sort(name: String?, _ filed: Filed) {
    if let name {
      if filed.kind == Filed.memo {
        text = name
      } else {
        finding = .init(
          kind: finding?.kind ?? .other, name: name, summary: finding?.summary, places: [],
          starts: finding?.starts, ends: finding?.ends, hours: nil)
      }
    }
    // A memo is never read, so there is nothing left to wait for.
    if filed.kind == Filed.memo { state = .settled }
    self.filed = filed
  }

  /// Takes in what reading it on its own found. `hadWords` is whether there was more to go on than a link or a picture.
  public mutating func learn(_ finding: SharedFinding, _ shops: [Shop], hadWords: Bool) {
    // Made a memo while it was read, it stays as the person wrote it.
    if filed?.kind == Filed.memo || state == .settled { return }
    self.finding = finding
    self.shops = shops
    let isUnread =
      shops.isEmpty && finding.name == nil && (finding.kind == .place || !hadWords)
    // Put into a project while it was read, it is still to be read for that.
    state = filed != nil ? .waiting : isUnread ? .unread : .found
  }
}
