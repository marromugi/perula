import Foundation
import Together

/// What one person may do with what is shown to them.
public enum Access: Equatable, Sendable { case view, edit }

/// Who the person wants to see something, as they choose it.
public struct Wish: Equatable, Sendable {
  public enum Range: Equatable, Sendable { case nobody, some, everyone }
  public var range: Range
  /// What each may do. Someone who isn't here sees it only when it is for everyone, and then only sees it.
  public var people: [Companion.ID: Access]
  public var leftOut: Set<Companion.ID>

  public init(
    _ range: Range = .nobody, people: [Companion.ID: Access] = [:],
    leftOut: Set<Companion.ID> = []
  ) {
    (self.range, self.people, self.leftOut) = (range, people, leftOut)
  }

  public func access(_ id: Companion.ID) -> Access? {
    switch range {
    case .nobody: nil
    case .some: people[id]
    case .everyone: leftOut.contains(id) ? nil : people[id] ?? .view
    }
  }
  /// Only one person at a time can edit, so whoever could before only sees it from now on.
  public mutating func set(_ id: Companion.ID, _ access: Access?) {
    if access == .edit {
      for (other, may) in people where may == .edit { people[other] = .view }
    }
    if range == .everyone, access == nil {
      leftOut.insert(id)
      people[id] = nil
    } else {
      leftOut.remove(id)
      people[id] = access
    }
  }
  /// Says what one of them may do, and with that whether it is shown to anyone at all. What was for everyone stays so.
  public mutating func allow(_ id: Companion.ID, _ access: Access?) {
    if range == .nobody { (range, people, leftOut) = (.some, [:], []) }
    set(id, access)
    if range == .some, people.isEmpty { range = .nobody }
  }
  /// Whether those the person connects with later see it too. Those of today see what they did.
  public mutating func isForLater(_ isOn: Bool, knowing: [Companion.ID]) {
    let now = knowing.reduce(into: [Companion.ID: Access]()) { $0[$1] = access($1) }
    people = now
    leftOut = isOn ? Set(knowing).subtracting(now.keys) : []
    range = isOn ? .everyone : now.isEmpty ? .nobody : .some
  }
}

extension SharedProject {
  /// Shown by this person to another, or used together with them.
  public var access: Access { isViewing == true ? .view : .edit }
  /// The names one thing may go by between the two.
  static func names(of thing: UUID) -> [String] {
    ["item:\(thing)", "plan:\(thing)", "entry:\(thing)"]
  }
  /// What the other put in.
  var theirs: Set<UUID> {
    Set(
      replica.items.keys.filter { name in
        replica.text(name, "by").map { $0 != replica.me } ?? false
      }.compactMap { UUID(uuidString: String($0.drop { $0 != ":" }.dropFirst())) })
  }
  /// What is hidden here because the other keeps it to themself.
  var withheldByOther: Set<UUID> {
    hidden.filter { thing in
      Self.names(of: thing).contains {
        replica.isGoneByOther($0) && replica.text($0, Replica.gone) == Replica.withheld
      }
    }
  }
  /// Offered to this person, and nothing of it came yet.
  public var isUnopened: Bool { !isHosted && seen == 0 && replica.items.isEmpty }
  /// Someone else's, which this person can only see.
  public var isSeen: Bool { isViewing == true && !isHosted && !isEnded }

  public static func thing(_ item: String) -> UUID? {
    UUID(uuidString: String(item.drop { $0 != ":" }.dropFirst()))
  }

  /// Takes in what the other changed, and tells what is not as it was.
  public mutating func take(_ change: Change) -> (fields: Set<String>, isNew: Bool) {
    let item = change.item, id = Self.thing(item)
    let isUnheardOf = replica.items[item] == nil
    let isNew = isUnheardOf || replica.isGone(item)
    let isBroughtBack = replica.isGoneByOther(item) && change.fields.keys.contains(Replica.gone)
    let isMine = replica.text(item, "by") == replica.me
    let fields = replica.take(change)
    if let id {
      if isUnheardOf, hidden.contains(id) { own = (own ?? []).union([id]) }
      // A copy from an earlier time stays with the person, until the other shows them the same thing again.
      if !isHosted, isUnheardOf || isBroughtBack, !isMine, !replica.isGone(item) {
        hidden.remove(id)
      }
      // The other keeps their own to themself, and so does this person.
      if replica.isGoneByOther(item), replica.text(item, Replica.gone) == Replica.withheld,
        isMine || own?.contains(id) == true
      {
        hidden.insert(id)
      }
    }
    // Hidden from the other, it is no longer theirs to change, and what they did before they heard of it changes nothing.
    let isHidden = hidden.contains { Self.names(of: $0).contains(item) }
    return isHidden ? ([], false) : (fields, isNew)
  }
}

extension TogetherFile {
  func isPerson(_ id: Companion.ID) -> Bool {
    companions.contains { $0.id == id && $0.agent == nil && !$0.isGone }
  }
  /// The people this person shows it to or uses it with.
  public func shown(_ id: UUID) -> [SharedProject] {
    spaces.filter { $0.project == id && !$0.isEnded && !$0.isSeen && isPerson($0.companion) }
  }
  /// What was shared before there were audiences was shown whole, but for what was hidden one by one, and stays so. What
  /// was hidden from someone who is gone by now, or from an agent, stays hidden from whoever comes next.
  public func audience(_ id: UUID) -> Audience {
    audiences?.first { $0.id == id }
      ?? Audience(
        id: id,
        onlyMe: spaces.filter { $0.project == id }.reduce(into: []) { $0.formUnion($1.hidden) })
  }
  public func wish(_ id: UUID) -> Wish {
    let audience = audience(id), shown = shown(id)
    return Wish(
      audience.isForAll ? .everyone : shown.isEmpty ? .nobody : .some,
      people: .init(shown.map { ($0.companion, $0.access) }, uniquingKeysWith: { $1 }),
      leftOut: audience.isForAll ? audience.leftOut : [])
  }
  private mutating func keep(_ audience: Audience) {
    audiences = (audiences ?? []).filter { $0.id != audience.id } + [audience]
  }

  /// An earlier version could show only what came after it was shared. All of it is shown now, but for what the person
  /// or the one it is used with keeps to themself. What someone else shared keeps what was this person's own before.
  /// So do the person's own words on what is shown by this, which are `words` by project, until they show those.
  public mutating func showAll(words: (UUID) -> [UUID: OwnWords]) {
    for var audience in audiences ?? [] where !audience.isAll {
      for index in spaces.indices
      where spaces[index].project == audience.id && spaces[index].isHosted
        && !spaces[index].isEnded && isPerson(spaces[index].companion)
      {
        let space = spaces[index]
        // Who only sees it can't have their own written over.
        let copies = space.access == .edit ? ownCopies(of: audience.id, space.companion) : []
        spaces[index].hidden = audience.onlyMe.union(space.withheldByOther)
          .union(space.hidden.intersection(copies))
        let shown = space.hidden.subtracting(spaces[index].hidden)
        if !shown.isEmpty {
          spaces[index].holdBackMore(words(audience.id).filter { shown.contains($0.key) })
        }
      }
      (audience.isAll, audience.before) = (true, [])
      keep(audience)
    }
  }
  /// What someone who used it with the person before has a copy of, which has been their own since.
  private func ownCopies(of id: UUID, _ companion: Companion.ID) -> Set<UUID> {
    Set(
      spaces.filter {
        $0.project == id && $0.companion == companion && $0.isEnded && $0.access == .edit
      }.flatMap { $0.replica.items.keys.compactMap(SharedProject.thing) })
  }

  /// Makes it so that those the person wants see all that is in it, and no one else. The keys are for what is new, to be
  /// kept before anything is sent.
  public mutating func publish(_ id: UUID, called name: String, isBook: Bool, to wish: Wish)
    -> [String: SealingKey]
  {
    var audience = audience(id)
    audience.isForAll = wish.range == .everyone
    audience.leftOut = wish.range == .everyone ? wish.leftOut : []
    keep(audience)
    var keys: [String: SealingKey] = [:]
    for companion in companions where companion.agent == nil && !companion.isGone {
      let now = shown(id).first { $0.companion == companion.id }, may = wish.access(companion.id)
      // What is hidden from them for reasons of its own stays so.
      if let now, now.access == may { continue }
      if let now { end(now.id) }
      guard let may else { continue }
      let made = open(
        id, called: name, isBook: isBook, to: companion.id, may,
        hidden: audience.onlyMe.union(now?.hidden ?? []),
        replacing: now?.isMade == true ? now?.id : nil)
      if let held = now?.heldBack, let index = spaces.firstIndex(where: { $0.id == made.space }) {
        spaces[index].heldBack = held
      }
      keys[made.space] = made.key
    }
    return keys
  }
  /// What is for everyone, for someone new to see. Only what the person said yes to while they were connecting.
  public mutating func welcome(
    _ companion: Companion.ID, _ named: (UUID) -> (String, isBook: Bool)?
  )
    -> [String: SealingKey]
  {
    var keys: [String: SealingKey] = [:]
    for var audience in audiences ?? [] where audience.isForAll {
      guard let (name, isBook) = named(audience.id), showsNext?.contains(audience.id) == true else {
        audience.leftOut.insert(companion)
        keep(audience)
        continue
      }
      let made = open(
        audience.id, called: name, isBook: isBook, to: companion, .view,
        hidden: audience.onlyMe, replacing: nil)
      keys[made.space] = made.key
    }
    showsNext = nil
    return keys
  }
  private mutating func open(
    _ id: UUID, called name: String, isBook: Bool, to companion: Companion.ID, _ may: Access,
    hidden: Set<UUID>, replacing old: String?
  ) -> (space: String, key: SealingKey) {
    let offer = Companion.Offer(
      space: freshID(), key: SealingKey(), project: id, name: name,
      isViewing: may == .view ? true : nil, isBook: isBook ? true : nil, replaces: old)
    spaces.append(
      SharedProject(
        id: offer.space, companion: companion, project: id, hidden: hidden, isMade: false,
        isHosted: true, isViewing: offer.isViewing, isBook: offer.isBook))
    if let index = companions.firstIndex(where: { $0.id == companion }) {
      companions[index].outbox.append(offer)
    }
    return (offer.space, offer.key)
  }

  /// What this iPhone has is the person's own, and no offer may reach into it. Only whoever shared it with them
  /// before may do so again, while it is shown to nobody else, and not once the person stopped using it with them.
  private func isTheirs(_ id: UUID, _ companion: Companion.ID) -> Bool {
    !audience(id).isForAll
      && shown(id).allSatisfy { $0.companion == companion }
      && spaces.last {
        $0.project == id && $0.companion == companion && !$0.isHosted && $0.access == .edit
      }.map { $0.isLeft != true } ?? false
  }
  /// Takes up what someone else shares. `here` is what this iPhone has of it from before, which stays with the person,
  /// or nothing when it doesn't have the thing at all. Nothing comes of it when it was taken up already, or when it
  /// is declined, which the other is told by the space being left.
  @discardableResult public mutating func join(
    _ offer: Companion.Offer, from companion: Companion.ID, here: Set<UUID>?
  ) -> SharedProject? {
    guard isPerson(companion), !spaces.contains(where: { $0.id == offer.space }) else { return nil }
    guard offer.isViewing == true || here == nil || isTheirs(offer.project, companion) else {
      if !leaving.contains(offer.space) { leaving.append(offer.space) }
      return nil
    }
    for old in spaces where old.project == offer.project && !old.isEnded {
      let isTheirs = old.companion == companion && !old.isHosted
      if old.isSeen ? isTheirs : offer.isViewing != true || isTheirs {
        end(old.id, byOther: true)
      }
    }
    if offer.isViewing != true, var audience = audiences?.first(where: { $0.id == offer.project }) {
      (audience.isForAll, audience.leftOut) = (false, [])
      keep(audience)
    }
    let space = SharedProject(
      id: offer.space, companion: companion, project: offer.project,
      hidden: offer.isViewing == true ? [] : here ?? [], isMade: true, isHosted: false,
      isViewing: offer.isViewing, isBook: offer.isBook, name: offer.name)
    spaces.append(space)
    return space
  }

  /// Nothing more goes through it. What could only be seen is no longer here. An offer that was not sent yet has nothing left to offer.
  public mutating func end(_ space: String, byOther: Bool = false, at now: Date = .now) {
    guard let index = spaces.firstIndex(where: { $0.id == space && !$0.isEnded }) else { return }
    if !byOther { spaces[index].leftAt = now }
    (spaces[index].isEnded, spaces[index].outbox) = (true, [])
    if spaces[index].isViewing == true { spaces[index].replica = Replica() }
    if spaces[index].isMade, !leaving.contains(space) { leaving.append(space) }
    for who in companions.indices {
      companions[who].outbox.removeAll { $0.space == space }
    }
  }
  /// The person stops it themself.
  public mutating func leave(_ space: String) {
    guard let index = spaces.firstIndex(where: { $0.id == space && !$0.isEnded }) else { return }
    spaces[index].isLeft = true
    end(space)
  }
  /// Those left before word of what comes in their place is sent, and those left after it.
  public var leavingFirst: [String] {
    let replaced = Set(
      companions.filter { !$0.isGone }.flatMap { $0.outbox.compactMap(\.replaces) })
    return leaving.filter { !replaced.contains($0) }
  }

  /// As it was shown, to go back to.
  public struct Before {
    public let wish: Wish
    fileprivate let audience: Audience
    fileprivate let hidden: [Companion.ID: Set<UUID>]
    /// Everyone the person knew then.
    fileprivate let known: Set<Companion.ID>
  }
  public func before(_ id: UUID) -> Before {
    Before(
      wish: wish(id), audience: audience(id),
      hidden: .init(shown(id).map { ($0.companion, $0.hidden) }, uniquingKeysWith: { $1 }),
      known: Set(companions.map(\.id)))
  }
  /// What was put in since stays as it would have been.
  public mutating func goBack(
    to before: Before, _ id: UUID, called name: String, isBook: Bool
  ) -> [String: SealingKey] {
    let onlyMe = audience(id).onlyMe, seeing = Set(shown(id).map(\.companion))
    // Met since, someone was never said yes to for this.
    let new = Set(companions.filter { isPerson($0.id) }.map(\.id)).subtracting(before.known)
      .subtracting(seeing)
    var wish = before.wish
    if wish.range == .everyone { wish.leftOut.formUnion(new) }
    let keys = publish(id, called: name, isBook: isBook, to: wish)
    var audience = before.audience
    (audience.onlyMe, audience.leftOut) = (onlyMe, wish.leftOut)
    keep(audience)
    for index in spaces.indices where spaces[index].project == id && !spaces[index].isEnded {
      if let hidden = before.hidden[spaces[index].companion] {
        spaces[index].hidden = hidden.union(onlyMe)
      }
    }
    return keys
  }

  /// Keeps one thing from everyone it would be shown to, or shows it to all of them.
  public mutating func hide(_ thing: UUID, _ isHidden: Bool, in id: UUID) {
    var audience = audience(id)
    if isHidden {
      audience.onlyMe.insert(thing)
    } else {
      audience.onlyMe.remove(thing)
    }
    keep(audience)
    for index in spaces.indices where spaces[index].project == id && !spaces[index].isEnded {
      if isHidden {
        spaces[index].hidden.insert(thing)
      } else {
        spaces[index].hidden.remove(thing)
      }
    }
  }
  /// Puts one thing back as it was before it was hidden or shown. Whoever came since sees it as it was meant for all.
  public mutating func goBack(to before: Before, of thing: UUID, in id: UUID) {
    var audience = audience(id)
    func put(_ isIn: Bool, _ all: inout Set<UUID>) {
      if isIn { all.insert(thing) } else { all.remove(thing) }
    }
    put(before.audience.onlyMe.contains(thing), &audience.onlyMe)
    keep(audience)
    let wasKept = audience.onlyMe.contains(thing)
    for index in spaces.indices where spaces[index].project == id && !spaces[index].isEnded {
      put(
        before.hidden[spaces[index].companion].map { $0.contains(thing) } ?? wasKept,
        &spaces[index].hidden)
    }
  }
  /// The people who see one thing in it.
  public func seers(of thing: UUID, in id: UUID) -> [Companion.ID] {
    shown(id).filter { !$0.hidden.contains(thing) }.map(\.companion)
  }
  /// The people who see a plan, which nobody does who can't see the thing it is for.
  public func seers(ofPlan plan: UUID, for kept: UUID?, in id: UUID) -> [Companion.ID] {
    shown(id).filter { space in
      !space.hidden.contains(plan)
        && (kept.map { !space.hidden.contains($0) } ?? true || space.theirs.contains(plan))
    }.map(\.companion)
  }

  /// Those it was taken from who can see it until the server hears of it, or still use it when they could edit.
  public func stillSeeing(_ id: UUID, _ access: Access) -> [Companion.ID] {
    let now = Set(shown(id).map(\.companion))
    return spaces.filter {
      $0.project == id && $0.isEnded && leaving.contains($0.id) && !now.contains($0.companion)
        && isPerson($0.companion) && $0.access == access
    }.map(\.companion)
  }
  /// Those one thing was hidden from whose copy of it was not taken back yet.
  public func stillSeeing(_ thing: UUID, in id: UUID) -> [Companion.ID] {
    shown(id).filter { space in
      space.hidden.contains(thing)
        && SharedProject.names(of: thing).contains { name in
          space.outbox.contains { $0.change.item == name }
            || space.replica.items[name] != nil && !space.replica.isGone(name)
              && !space.replica.isOnlyByOther(name)
        }
    }.map(\.companion)
  }
  /// Those it is shown to who have not been told yet.
  public func notReached(_ id: UUID) -> [Companion.ID] {
    shown(id).filter { space in
      !space.isMade
        || companions.contains { $0.outbox.contains { $0.space == space.id } }
    }.map(\.companion)
  }
}
