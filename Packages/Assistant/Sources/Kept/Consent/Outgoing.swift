import Foundation
import Together

/// What goes along with something shown to a person who can only see it: not who put it in, nor who liked it.
public func forViewing(_ fields: [String: String?]) -> [String: String?] {
  fields.filter { $0.key != "by" && !$0.key.hasPrefix("like.") }
}

extension SharedProject {
  /// Whether the two have it as a to-do, or would if it were not kept from the other. One that was taken away stays so.
  fileprivate func hasToDo(_ name: String) -> Bool {
    let gone = replica.text(name, Replica.gone)
    return replica.items[name] != nil && (gone == nil || gone == Replica.withheld)
      && replica.text(name, "starts") == nil
  }
}

/// What of a project or a notebook one other is to have.
public struct Outgoing {
  /// What an agent is never given: the person is told what it sees, and these are not among it.
  public static let withheld = ["day", "summary", "shops"]
  /// Where the one it is used with is told the names of the others who see it.
  public static let audience = "audience"

  private var there: [(item: String, fields: [String: String?])]
  /// Not ready to be told of, and not gone either.
  private var held: Set<String> = []
  /// Plans kept back with what they are for.
  private var keptBack: Set<String> = []
  private let isForAgent: Bool
  /// The fields of the notebook that are not on this person's screen.
  private var putAway: Set<String> = []
  private var own: [String: OwnWords] = [:]

  /// `items` and `plans` are all there is in it, of which what is hidden goes nowhere. `own` gives what is on a card
  /// beyond the rest, for the one it is used with.
  public init(
    _ project: Project, _ items: [KeptItem], _ plans: [Arrival], to space: SharedProject,
    isForAgent: Bool, nameless: String, pictures: [PictureFile] = [],
    own: (KeptItem) -> OwnWords? = { _ in nil }
  ) {
    self.isForAgent = isForAgent
    there = [("project", ["name": project.name, "day": project.day.map(KeptItem.written)])]
    for item in items where !space.hidden.contains(item.id) {
      // Still being read, it has nothing to say yet.
      if item.state == .waiting || item.filed?.kind == nil {
        held.insert("item:\(item.id)")
      } else {
        let name = "item:\(item.id)"
        var fields = item.shared(nameless: nameless)
        if space.givesPictures(isForAgent: isForAgent, isMoney: false),
          case .some(let words) = space.tells(item.pictures.first, of: name, pictures)
        {
          fields[SharedProject.picture] = .some(words)
        }
        there.append((name, fields))
        if !isForAgent, space.tellsOwnWords, let own = own(item) { self.own[name] = own }
      }
    }
    // Plans and errands are shown to people alone.
    for plan in plans
    where !isForAgent && plan.project == project.id && !space.hidden.contains(plan.id) {
      let name = "plan:\(plan.id)", isOwnCue = [.leaving, .home].contains(plan.cue)
      // Where one leaves or comes home is nobody else's, but a to-do they have already is not taken from them for it.
      if isOwnCue, !space.hasToDo(name) { continue }
      // A plan tells of the thing it is for, so it is kept back with it, unless the other made it.
      if let kept = plan.kept, space.hidden.contains(kept), !space.theirs.contains(plan.id) {
        keptBack.insert(name)
        continue
      }
      var fields = plan.shared
      if space.replica.items[name] == nil || space.replica.unsaid(name).contains("at"),
        plan.starts == nil, !isOwnCue
      {
        fields["at"] = plan.at.map { $0.formatted(.iso8601) }
      }
      there.append((name, fields))
    }
  }
  public init(
    _ book: Notebook, _ entries: [Entry], to space: SharedProject, mine: Set<String>, name: String,
    pictures: [PictureFile] = []
  ) {
    isForAgent = false
    putAway = Set(book.fields.filter(\.isHidden).map(\.id.uuidString))
    there =
      [("book", book.shared(knowing: space.replica.fields("book")))]
      + entries.filter { $0.notebook == book.id && !space.hidden.contains($0.id) }.map { entry in
        let item = "entry:\(entry.id)"
        var fields = entry.shared(in: book, mine: mine, name: name)
        if !space.givesPictures(isForAgent: false, isMoney: book.isMoney) {
          fields[SharedProject.picture] = .some(nil)
        } else if case .some(let words) = space.tells(entry.picture, of: item, pictures) {
          fields[SharedProject.picture] = .some(words)
        }
        return (item, fields)
      }
  }

  /// Whether the notebook has a field of a type only a newer version knows.
  private func isUnread(_ field: String, in space: SharedProject) -> Bool {
    let key = "field.\(field)"
    return space.replica.text("book", key).map { retold(key, $0) == nil } ?? false
  }

  /// How many things the other is to have, apart from the project or the notebook itself.
  public var count: Int { there.count - 1 }

  /// Writes down what is not as the other has it, to be sent. `others` are the names of the rest who see it, which
  /// only the one who edits it with the person is told. False when all is as it was, and there is nothing to keep.
  @discardableResult public func tell(_ space: inout SharedProject, others: [String]) -> Bool {
    let whole = space.isBook == true ? "book" : "project"
    let (lent, heldBack) = (space.lent, space.heldBack)
    var changes: [Change?] = []
    for (item, var fields) in there {
      if let own = own[item], let id = SharedProject.thing(item), space.heldBack != nil {
        space.release(id, own)
        fields.merge(
          own.told(space.replica.fields(item), held: space.heldBack?[id] ?? [:]) { card in
            there.contains { $0.item == "item:\(card)" }
          }
        ) { $1 }
      }
      if isForAgent { Self.withheld.forEach { fields.removeValue(forKey: $0) } }
      if item != whole {
        fields[Replica.gone] = .some(nil)
        if space.replica.text(item, "by") == nil { fields["by"] = space.replica.me }
      }
      // Invited, one takes the name and day that are there.
      if item == whole, !space.isHosted, space.replica.items[item] == nil { continue }
      if item == whole, space.isHosted, space.access == .edit, !isForAgent {
        fields[Self.audience] = .some(others.isEmpty ? nil : others.joined(separator: "\n"))
      }
      // A notebook's fields come and go, and one that is gone is told of too. Put away by someone it is used with, it
      // is gone from their own screen alone.
      for old in space.replica.unsaid(item).union(space.replica.fields(item).keys)
      where (old.hasPrefix("field.") || old.hasPrefix("value.")) && fields[old] == nil
        && (space.isHosted || !putAway.contains(String(old.dropFirst(6))))
        && !isUnread(String(old.dropFirst(6)), in: space)
      { fields[old] = .some(nil) }
      for (field, word) in space.replica.fields(item) {
        if case .some(let ours) = fields[field], ours == retold(field, word) {
          fields[field] = word
        }
      }
      if space.access == .edit, space.replica.items[item] == nil,
        let id = SharedProject.thing(item)
      {
        space.own = (space.own ?? []).union([id])
      }
      for like in space.replica.unsaid(item) where like.hasPrefix("like.") {
        fields[like] = .some(space.replica.text(item, like))
      }
      changes.append(space.replica.set(item, space.access == .view ? forViewing(fields) : fields))
    }
    for item in space.replica.items.keys
    where item != whole && !there.contains(where: { $0.item == item }) && !held.contains(item)
      && !space.replica.isGone(item)
    {
      let isKeptBack =
        keptBack.contains(item)
        || SharedProject.thing(item).map(space.hidden.contains) ?? false
      // The other has it from themself, and it is theirs to keep.
      if isKeptBack, space.replica.isOnlyByOther(item) { continue }
      // What still waits to be sent of it stays here.
      let unsaid = space.outbox.filter { $0.change.item == item }
      // A like is written down nowhere else.
      unsaid.forEach { space.replica.unsay($0.change) { $0.hasPrefix("like.") } }
      space.outbox.removeAll { $0.change.item == item }
      changes.append(
        space.replica.set(
          item,
          // Only who it is used with can have it from before, so only they are told which of the two it is.
          [
            Replica.gone: isKeptBack && space.access == .edit && !isForAgent
              ? Replica.withheld : "1"
          ]))
    }
    let new = changes.compactMap(\.self)
    space.outbox += new.map { .init(change: $0) }
    space.doubtPictures()
    return !new.isEmpty || space.lent != lent || space.heldBack != heldBack
  }
}
