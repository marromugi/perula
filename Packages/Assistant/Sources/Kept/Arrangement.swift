import Cards
import Foundation

nonisolated extension CardEdits {
  /// What becomes of a plan or something to do.
  public struct Arrangement: Equatable, Sendable {
    public var id: Card.ID
    public var isRemoved: Bool
    public var name: String?
    public var starts: Date?
    /// Of these, nothing at all when it stays, and nothing inside when it is taken away.
    public var about: Card.ID??, link: URL??
    /// Only for something to do.
    public var isDone: Bool
    public init(
      id: Card.ID, isRemoved: Bool = false, name: String? = nil, starts: Date? = nil,
      about: Card.ID?? = nil, link: URL?? = nil, isDone: Bool = false
    ) {
      (self.id, self.isRemoved, self.name, self.starts) = (id, isRemoved, name, starts)
      (self.about, self.link, self.isDone) = (about, link, isDone)
    }
    mutating func take(_ new: Self) {
      (isRemoved, isDone) = (isRemoved || new.isRemoved, isDone || new.isDone)
      (name, starts) = (new.name ?? name, new.starts ?? starts)
      (about, link) = (new.about ?? about, new.link ?? link)
    }
  }
}

extension Arrival {
  /// What comes to it, as one that stays. What it is about has to be there still.
  public mutating func take(_ new: CardEdits.Arrangement) {
    if let name = new.name { title = name }
    if let starts = new.starts, starts != self.starts { move(to: starts) }
    if let about = new.about { kept = about.flatMap(UUID.init) }
    if let link = new.link { self.link = link }
    if new.isDone, starts == nil, answer == nil { (answer, answered) = (.yes, .now) }
  }
  /// It is told of as long before as it was.
  private mutating func move(to starts: Date) {
    let ahead = self.starts.flatMap { old in at.map { max(old.timeIntervalSince($0), 0) } } ?? 3600
    (self.starts, at) = (starts, starts.addingTimeInterval(-ahead))
  }

  /// Puts back what was written over, and nothing the person changed since. `wrote` is how it was left.
  public mutating func giveBack(_ new: CardEdits.Arrangement, from old: Arrival, wrote: Arrival) {
    if new.name != nil, title == wrote.title { title = old.title }
    if new.starts != nil, starts == wrote.starts {
      let isTold = at == wrote.at
      starts = old.starts
      at =
        isTold
        ? old.at
        : at.flatMap { at in
          wrote.starts.flatMap { wrote in
            old.starts?.addingTimeInterval(at.timeIntervalSince(wrote))
          }
        }
    }
    if new.about != nil, kept == wrote.kept { kept = old.kept }
    if new.link != nil, link == wrote.link { link = old.link }
    if new.isDone, answer == wrote.answer, answered == wrote.answered {
      (answer, answered) = (old.answer, old.answered)
    }
  }

  /// What it comes to, for the person to see. `nameOf` tells what the thing it is about is called.
  public func rows(_ new: CardEdits.Arrangement, _ nameOf: (UUID) -> String?)
    -> [Block.Changes.Row]
  {
    let when = { (date: Date?) in date.map { Worth.words(KeptItem.moment($0, in: .current)) } }
    if new.isRemoved {
      return [
        .init(card: new.id, name: title, what: Block.Changes.removed, was: when(starts))
      ]
    }
    var after = self
    after.take(new)
    var rows: [Block.Changes.Row] = []
    let add = { (what: String, was: Worth?, now: Worth?) in
      guard was != now else { return }
      rows.append(.init(card: new.id, name: title, what: what, was: was, now: now))
    }
    add(Block.Changes.name, .words(title), .words(after.title))
    add(Block.Changes.starts, when(starts), when(after.starts))
    add(
      "について", kept.flatMap(nameOf).map(Worth.words), after.kept.flatMap(nameOf).map(Worth.words))
    add(
      "リンク", link.map { .words($0.absoluteString) }, after.link.map { .words($0.absoluteString) })
    if after.answer != answer { add(Block.Changes.done, nil, .flag(true)) }
    return rows
  }
}
