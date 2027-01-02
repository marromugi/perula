import Cards
import Kept
import SwiftUI

/// Does to the cards what a script would have done, once it may.
struct Changing {
  let edits: CardEdits
  /// The cards that what is taken away points to go along.
  var withOthers = false
  private let bag = Bag.shared, projects = Projects.shared, now = Now.shared,
    sharing = Sharing.shared, notebooks = Notebooks.shared,
    pockets = Pockets.shared

  init(_ edits: CardEdits) { self.edits = edits }
  /// The same but for what the person said no to.
  func without(_ cards: Set<Card.ID>) -> Changing { Changing(edits.without(cards)) }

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
  /// The plans and things to do that are still ahead, as they are now.
  private var arranged: [(old: Arrival, new: CardEdits.Arrangement)] {
    edits.arrangements.compactMap { new in
      guard let old = arrival(new.id), old.answer == nil else { return nil }
      if case .some(let about?) = new.about, kept(about) == nil { return nil }
      return (old, new)
    }
  }
  private var things: [CardEdits.Thing] {
    edits.things.filter { $0.home == nil || project($0.home) != nil }
  }
  /// The pockets that are laid out anew.
  private var pages: [(pocket: Pocket, parts: [LaidPart])] {
    edits.layings.compactMap { laying in
      guard let pocket = Pockets.holding(laying.id) else { return nil }
      let page = pockets.page(pocket)
      let parts = laying.laid(on: page, in: Safekeeping.shared.keeper?.contents)
      return parts.isEmpty || parts == page ? nil : (pocket, parts)
    }
  }
  /// The pockets that get another icon or colour. One that is made with it is there once the cards are changed.
  private var dressed: [(pocket: Pocket, new: CardEdits.Dressing)] {
    edits.dressings.compactMap { new in
      guard let pocket = Pockets.holding(new.id) else { return nil }
      let look = pockets.look(pocket)
      return look.taking(new) == look ? nil : (pocket, new)
    }
  }
  /// The pockets that get another number at their head.
  private var tallied: [(pocket: Pocket, tally: String?)] {
    edits.tallyings.compactMap { new in
      guard let pocket = Pockets.holding(new.id), pockets.tally(pocket) != new.tally else {
        return nil
      }
      return (pocket, new.tally)
    }
  }
  /// The articles that come out otherwise than they are.
  private var articles: [(id: UUID, article: Article)] {
    edits.writings.compactMap { writing in
      guard let id = UUID(uuidString: writing.id), kept(writing.id) != nil,
        let article = Articles.shared.article(writing), article != Articles.shared.article(on: id)
      else { return nil }
      return (id, article)
    }
  }
  /// What is done to the cards themselves, as they are now.
  private var reworking: Reworking? {
    Safekeeping.shared.keeper.map { Reworking(edits, in: $0) }
  }
  private func arrival(_ card: String) -> Arrival? {
    now.arrivals.first { $0.id.uuidString == card }
  }
  private func project(_ id: String?) -> Project? {
    id.flatMap(UUID.init).flatMap { projects.project($0) ?? reworking?.made($0) }
      .flatMap { $0.isPutAway ? nil : $0 }
  }

  /// What the things that are taken away point to.
  var others: Others? { reworking?.others(\.title) }

  /// What is done to the pockets on this iPhone alone.
  private var ofPockets: [Block.Changes.Row] {
    let laid = pages.map { ($0.pocket, Block.Changes.laid) }
    let looks = dressed.map { ($0.pocket, Block.Changes.look) }
    let tallies = tallied.map { ($0.pocket, Block.Changes.tally) }
    return (laid + looks + tallies).map { .init(card: $0.id, name: $0.name, what: $1) }
  }

  /// What it comes to by now.
  var rows: [Block.Changes.Row] {
    (reworking?.rows(\.title) ?? [])
      + things.map { new in
        .init(
          card: new.id, name: new.name ?? new.link?.host() ?? "", what: Block.Changes.thing,
          home: project(new.home)?.name, link: new.link?.absoluteString)
      }
      + changes.flatMap { item, change in
        item.rows(change, called: item.title) { project($0.uuidString)?.name }
      }
      + arranged.flatMap { old, new in
        old.rows(new) { kept($0.uuidString)?.title }
      }
      + ofPockets
      + edits.writings.flatMap { writing -> [Block.Changes.Row] in
        let new = things.first { edits.made[$0.id]?.uuidString == writing.id }
        guard new != nil || articles.contains(where: { $0.id.uuidString == writing.id }) else {
          return []
        }
        let name = kept(writing.id)?.title ?? new?.name ?? ""
        return [
          writing.memos.isEmpty ? nil : Block.Changes.article,
          writing.gone.isEmpty ? nil : Block.Changes.memosGone,
        ].compactMap(\.self).map { .init(card: writing.id, name: name, what: $0) }
      }
      + additions.map { new in
        .init(
          card: new.id, name: new.name,
          what: new.starts == nil ? Block.Changes.todo : Block.Changes.plan,
          now: new.starts.map { .words(KeptItem.moment($0, in: .current)) },
          home: project(new.home)?.name, about: kept(new.about)?.title,
          link: new.link?.absoluteString)
      }
  }

  var needsWord: Bool {
    edits.needsWord(seenIn: audience) {
      arrival($0).map { $0.starts != nil || $0.event != nil } ?? false
    }
  }
  /// The others who see any of it, in words. Nothing also when they can't be named now.
  var seers: String? {
    let names = Set(audience.compactMap(sharing.partner))
    return names.isEmpty ? nil : names.sorted().formatted(.list(type: .and))
  }
  private var audience: Set<UUID> {
    let home = { [bag, projects, notebooks] (card: String) in
      bag.items.first { $0.id.uuidString == card }?.filed?.project ?? arrival(card)?.project
        ?? UUID(uuidString: card).flatMap { id in
          notebooks.entry(id)?.notebook ?? projects.project(id)?.id ?? notebooks.book(id)?.id
        }
    }
    return edits.seenIn(homeOf: home) { [sharing] card in
      UUID(uuidString: card).map { sharing.isHidden($0, in: home(card)) } ?? false
    } isSeen: { [sharing] in
      sharing.isSeen($0)
    }
  }

  /// Puts the plans on the calendar. Nothing when one could not be, and then none is left there.
  func plan() async -> [Arrival]? {
    if arranged.contains(where: { $0.old.event != nil }) {
      guard await now.mayPlan() else { return nil }
    }
    var made: [Arrival] = []
    for new in additions {
      guard let starts = new.starts else { continue }
      guard
        let arrival = await now.book(
          new.name, at: starts, in: project(new.home)?.id, about: kept(new.about)?.id,
          link: new.link)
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

  /// Changes and takes away what was planned already, and gives the ways back. Nothing when the calendar refused any,
  /// and then all of it is as it was.
  private func arrange() -> [() -> Bool]? {
    var backs: [() -> Bool] = [], later: [Arrival] = []
    for (old, change) in arranged {
      if change.isRemoved {
        let isThere = { [projects] (id: Project.ID) in projects.project(id) != nil }
        guard let back = now.takeOff(old, isThere: isThere) else {
          backs.reversed().forEach { _ = $0() }; return nil
        }
        backs.append(back)
        continue
      }
      var wrote = old
      wrote.take(change)
      if old.event != nil, wrote.starts != nil {
        guard let event = now.write(wrote, was: old) else {
          backs.reversed().forEach { _ = $0() }
          return nil
        }
        wrote.event = event
      }
      now.hold(wrote)
      later.append(wrote)
      backs.append { [now, wrote] in
        guard let left = now.arrivals.first(where: { $0.id == old.id }) else { return true }
        var back = left
        back.giveBack(change, from: old, wrote: wrote)
        if left.event != nil, back.starts != nil {
          guard let event = now.write(back, was: left, isBack: true) else { return false }
          back.event = event
        }
        now.hold(back)
        Task { await now.put(back) }
        return true
      }
    }
    for one in later { Task { await now.put(one) } }
    return backs
  }

  /// Does to the cards themselves what is to be done to them, all of it or none, and gives the way back.
  private func rework() -> (() -> Bool)? {
    guard !edits.reworks.isEmpty else { return { true } }
    guard let keeper = Safekeeping.shared.keeper, let reworking else { return nil }
    let before = keeper.files, drawn = Articles.shared.pictures(on: before.items.map(\.id))
    guard let done = try? keeper.apply(reworking.edits(withOthers: withOthers)) else { return nil }
    Safekeeping.reread()
    let gone = before.items.filter { old in !bag.items.contains { $0.id == old.id } }
    let left = Set(Articles.shared.pictures(on: bag.items.map(\.id)))
    Safekeeping.leave(
      gone.flatMap(\.pictures) + drawn.filter { !left.contains($0) }, of: .things)
    gone.forEach { projects.forget($0.id) }
    Safekeeping.leave(
      before.notebooks.entries.filter { notebooks.entry($0.id) == nil }.compactMap(\.picture),
      of: .records)
    return { [projects, edits] in
      // What the person put into a pocket that goes again is kept, as when they delete one.
      for id in edits.made.values {
        if let pocket = projects.project(id), !projects.items(id).isEmpty {
          projects.remove(pocket)
        }
      }
      guard (try? keeper.undo(done)) != nil else { return false }
      Safekeeping.reread()
      return true
    }
  }

  /// Does all the rest, and gives the way back, which tells whether all of it went back. Nothing when none was done.
  func apply(planned: [Arrival]) -> (() -> Bool)? {
    let changed = changes
    guard let backs = arrange() else { return nil }
    guard let unwork = rework() else {
      backs.reversed().forEach { _ = $0() }
      return nil
    }
    let new = things.compactMap { thing in edits.made[thing.id].map { KeptItem(thing, id: $0) } }
    new.forEach(bag.receive)
    if new.contains(where: { $0.state == .waiting }) { Task { await bag.lookUp() } }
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
    var unwrite = Articles.shared.write(articles)
    let isWritten = unwrite != nil
    let relaid = pages.map { pockets.lay($0.parts, in: $0.pocket) }
    let undress = dressed.map { pockets.dress($0.pocket, $0.new) }
    let untally = tallied.map { pockets.tally($0.pocket, $0.tally) }
    let wrote = bag.items
    let todos = additions.filter { $0.starts == nil }.map { new in
      Arrival(
        title: new.name, cue: .undecided, kept: kept(new.about)?.id, project: project(new.home)?.id,
        link: new.link)
    }
    for todo in todos { Task { await now.put(todo) } }
    let deeds = planned.compactMap(now.tell)
    var left = (planned: planned, backs: backs)
    let back = { [bag, now, projects] in
      // As the calendar has them by now.
      now.follow()
      // First what the calendar may refuse. The rest waits until all of that is gone.
      left.planned.removeAll { plan in
        guard let plan = now.arrivals.first(where: { $0.id == plan.id }) else { return true }
        return now.remove(plan, withPlan: true)
      }
      // What went back once is not put back again.
      left.backs.removeAll { $0() }
      guard left.planned.isEmpty, left.backs.isEmpty else { return false }
      if let undo = unwrite {
        guard undo() else { return false }
        unwrite = nil
      }
      projects.takeBack(Set(deeds))
      // One the person laid since is theirs.
      relaid.forEach { _ = $0() }
      undress.forEach { $0() }
      untally.forEach { $0() }
      for item in bag.items where new.map(\.id).contains(item.id) { bag.remove(item) }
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
      guard unwork() else { return false }
      Task { await bag.lookUp() }
      return true
    }
    guard isWritten else {
      _ = back()
      return nil
    }
    return back
  }
}

extension Now {
  /// Puts a plan on the calendar and among what is ahead. Nothing when it could not be.
  func book(_ title: String, at starts: Date, in project: UUID?, about kept: UUID?, link: URL?)
    async -> Arrival?
  {
    var arrival = Arrival(
      title: title, at: starts.addingTimeInterval(-3600), starts: starts, kept: kept,
      project: project, link: link)
    guard let event = await plan(arrival, was: nil) else { return nil }
    arrival.event = event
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
