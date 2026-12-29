import Kept
import SwiftUI

/// Does to the cards what a script would have done, once it may.
struct Changing {
  let edits: CardEdits
  private let bag = Bag.shared, projects = Projects.shared, now = Now.shared,
    sharing = Sharing.shared

  init(_ edits: CardEdits) { self.edits = edits }

  /// What is still there to be changed, and where it goes is too.
  private var changes: [(item: KeptItem, change: CardEdits.Change)] {
    edits.changes.compactMap { change in
      guard let item = bag.items.first(where: { $0.id.uuidString == change.id }) else { return nil }
      if case .note(let id)? = change.home, project(id) == nil { return nil }
      return (item, change)
    }
  }
  private var additions: [CardEdits.Addition] {
    edits.additions.filter { $0.home == nil || project($0.home) != nil }
  }
  private func project(_ id: String?) -> Project? {
    id.flatMap(UUID.init).flatMap(projects.project).flatMap { $0.isPutAway ? nil : $0 }
  }

  /// What it comes to by now.
  var rows: [Block.Changes.Row] {
    changes.flatMap { item, change in
      item.rows(change, called: item.title) { projects.project($0)?.name }
    }
      + additions.map { new in
        .init(
          name: new.name, what: new.starts == nil ? Block.Changes.todo : Block.Changes.plan,
          now: new.starts.map { .words(KeptItem.moment($0, in: .current)) })
      }
  }

  var needsWord: Bool { edits.needsWord(seenIn: audience) }
  /// The others who see any of it, in words. Nothing also when they can't be named now.
  var seers: String? {
    let names = Set(audience.compactMap(sharing.partner))
    return names.isEmpty ? nil : names.sorted().formatted(.list(type: .and))
  }
  private var audience: Set<UUID> {
    let home = { [bag] (card: String) in
      bag.items.first { $0.id.uuidString == card }?.filed?.project
    }
    return edits.seenIn(homeOf: home) { [sharing] card in
      UUID(uuidString: card).map { sharing.isHidden($0, in: home(card)) } ?? false
    } isSeen: { [sharing] in
      sharing.isSeen($0)
    }
  }

  /// Puts the plans on the calendar. Nothing when one could not be, and then none is left there.
  func plan() async -> [Arrival]? {
    var made: [Arrival] = []
    for new in additions {
      guard let starts = new.starts else { continue }
      guard
        let arrival = await now.book(
          new.name, at: starts, in: project(new.home)?.id, about: kept(new.about))
      else {
        made.forEach { now.remove($0, withPlan: true) }
        return nil
      }
      made.append(arrival)
    }
    return made
  }
  private func kept(_ card: String?) -> UUID? {
    bag.items.first { $0.id.uuidString == card }?.id
  }

  /// Does all the rest, and gives the way back.
  func apply(planned: [Arrival]) -> () -> Void {
    let before = bag.items, changed = changes
    for (item, change) in changed {
      switch change.home {
      case .note(let id)?:
        if let project = project(id)?.id, project != item.filed?.project {
          bag.move(item.id, to: project)
          if let old = item.filed {
            bag.alter(item.id) { $0.filed = $0.filed?.keeping(old) }
          }
        }
      case .outside?: if let filed = item.filed { bag.take(item.id, outOf: filed.project) }
      case nil: break
      }
      bag.alter(item.id) { $0.take(change) }
    }
    let wrote = bag.items
    var todos: [Arrival] = []
    for new in additions where new.starts == nil {
      let todo = Arrival(
        title: new.name, cue: .undecided, kept: kept(new.about), project: project(new.home)?.id)
      todos.append(todo)
      Task { await now.put(todo) }
    }
    return { [bag, now] in
      bag.restore(changed.map(\.item.id), from: before)
      for (item, change) in changed {
        guard let wrote = wrote.first(where: { $0.id == item.id }) else { continue }
        bag.alter(item.id) { $0.giveBack(change, from: item, wrote: wrote) }
      }
      // By now they may say something else.
      let ids = { (all: [Arrival]) in Set(all.map(\.id)) }
      for arrival in now.arrivals where ids(planned).contains(arrival.id) {
        now.remove(arrival, withPlan: true)
      }
      for arrival in now.arrivals where ids(todos).contains(arrival.id) {
        now.remove(arrival, withPlan: false)
      }
    }
  }
}

extension Now {
  /// Puts a plan on the calendar and among what is ahead. Nothing when it could not be.
  func book(_ title: String, at starts: Date, in project: UUID?, about kept: UUID?) async
    -> Arrival?
  {
    guard let event = await plan(title, at: starts, changing: nil) else { return nil }
    let arrival = Arrival(
      title: title, at: starts.addingTimeInterval(-3600), event: event, starts: starts, kept: kept,
      project: project)
    await put(arrival)
    if let project {
      Projects.shared.did(
        .init(
          project: project, item: kept,
          words: String(localized: .planAddedWhat(KeptItem.say(starts, true), title)), isSeen: true)
      )
    }
    return arrival
  }
}
