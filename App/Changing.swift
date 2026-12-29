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
          card: new.id, name: new.name,
          what: new.starts == nil ? Block.Changes.todo : Block.Changes.plan,
          now: new.starts.map { .words(KeptItem.moment($0, in: .current)) },
          home: project(new.home)?.name, about: kept(new.about)?.title)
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
          new.name, at: starts, in: project(new.home)?.id, about: kept(new.about)?.id)
      else {
        made.forEach { now.remove($0, withPlan: true) }
        return nil
      }
      made.append(arrival)
    }
    return made
  }
  private func kept(_ card: String?) -> KeptItem? {
    bag.items.first { $0.id.uuidString == card }
  }

  /// Does all the rest, and gives the way back, which tells whether all of it went back.
  func apply(planned: [Arrival]) -> () -> Bool {
    let changed = changes
    for (item, change) in changed {
      switch change.home {
      case .note(let id)?:
        if let project = project(id)?.id, project != item.filed?.project {
          bag.move(item.id, to: project)
          // What is known of it from another project goes along, and is not read anew.
          if item.filed != nil {
            bag.alter(item.id) {
              ($0.filed, $0.state, $0.tries, $0.next) = (
                item.filed, item.state, item.tries, item.next
              )
              $0.go(to: project)
            }
          }
        }
      case .outside?: if let filed = item.filed { bag.take(item.id, outOf: filed.project) }
      case nil: break
      }
      bag.alter(item.id) { $0.take(change) }
    }
    let wrote = bag.items
    let todos = additions.filter { $0.starts == nil }.map { new in
      Arrival(
        title: new.name, cue: .undecided, kept: kept(new.about)?.id, project: project(new.home)?.id)
    }
    for todo in todos { Task { await now.put(todo) } }
    let deeds = planned.compactMap(now.tell)
    return { [bag, now, projects] in
      // First what the calendar may refuse. The rest waits until all of that is gone.
      let isOut = now.arrivals.filter { planned.map(\.id).contains($0.id) }.map {
        now.remove($0, withPlan: true)
      }.allSatisfy(\.self)
      guard isOut else { return false }
      projects.takeBack(Set(deeds))
      // One that has a time by now is the person's.
      for todo in now.arrivals where todos.map(\.id).contains(todo.id) && todo.event == nil {
        now.remove(todo, withPlan: false)
      }
      let home = { (id: UUID) in bag.items.first { $0.id == id }?.filed?.project }
      for (item, change) in changed {
        guard let wrote = wrote.first(where: { $0.id == item.id }) else { continue }
        var change = change
        // Where it was may be gone.
        if let old = item.filed?.project, projects.project(old) == nil { change.home = nil }
        let left = home(item.id)
        bag.alter(item.id) { $0.giveBack(change, from: item, wrote: wrote) }
        if let left, home(item.id) != left { projects.forget(item.id, in: left) }
      }
      Task { await bag.lookUp() }
      return true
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
    return arrival
  }
  /// Leaves word of a plan in its project.
  @discardableResult func tell(_ plan: Arrival) -> Deed.ID? {
    guard let project = plan.project, let starts = plan.starts else { return nil }
    let deed = Deed(
      project: project, item: plan.kept,
      words: String(localized: .planAddedWhat(KeptItem.say(starts, true), plan.title)), isSeen: true
    )
    Projects.shared.did(deed)
    return deed.id
  }
}
