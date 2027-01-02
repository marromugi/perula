import Assistant
import Foundation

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

  /// Goes to another project with all that is known of it, and then waits to be fitted to that one. `kinds` are those
  /// that are there, and `mayBeRead` tells whether anything of it can go to Claude.
  public mutating func move(
    to project: UUID, with change: CardEdits.Change? = nil, kinds: [String],
    mayBeRead: (KeptItem) -> Bool
  ) {
    go(to: project)
    if let change {
      // What the person says of it here is no reason to leave it unread.
      if filed?.kind != Filed.memo { state = .found }
      take(change)
    }
    if filed?.kind == Filed.memo { return }
    (state, tries, next) = (.waiting, 0, nil)
    guard mayBeRead(self) else {
      if link == nil, text == nil, pictures.isEmpty {
        state = .settled
        if filed?.kind == nil { filed?.kind = Filed.other }
      }
      return
    }
    // Claude says what it is here, unless the person did or it is a kind they have here.
    if change?.fields[CardEdits.kind] == nil, let kind = filed?.kind, !kinds.contains(kind) {
      filed?.kind = nil
    }
  }

  /// Takes in what it was read to be for its project. What was known of it is not lost where the reading has less.
  public mutating func fit(_ read: Filed, name: String?, _ found: [Shop]) {
    guard let filed else { return }
    if shops.isEmpty || (shops.count == 1 && !shops[0].isSure && !found.isEmpty) { shops = found }
    var read = read
    if shops.count == 1, shops[0].isSure, let station = shops[0].station,
      Measure.walk(read.text(Filed.place)) == nil
    {
      read.set(Filed.place, station, .looked)
    }
    if read.kind == nil { read.kind = Filed.other }
    self.filed = read.keeping(filed)
    if var known = finding, known.name.flatMap(Self.unlessBlank) != nil {
      known.summary = known.summary ?? read.text(Filed.remark)
      if known.kind == .other, !shops.isEmpty { known.kind = .place }
      finding = known
    } else if let name {
      finding = .init(
        kind: shops.isEmpty ? .other : .place, name: name, summary: read.text(Filed.remark),
        places: [], starts: finding?.starts, ends: finding?.ends, hours: finding?.hours)
    }
    state = finding?.name == nil ? .unread : .found
  }
}
