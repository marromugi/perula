import Assistant
import Foundation
import Kept
import Security
import Together

/// Meets others and keeps what is shared the same on both iPhones. The keys never leave the two.
@Observable final class Sharing {
  enum Stage: Equatable {
    case none
    /// Mine to show, until then.
    case showing(URL, until: Date)
    case checking(Bond)
    case reading
    case invited(by: String)
    /// Said yes, and waits for the other's.
    case waiting(name: String, pictures: [String])
    case connected(name: String)
    case failed(String)
  }
  static let shared = Sharing()
  private(set) var stored = TogetherFile()
  let carrier = PictureCarrier()
  @ObservationIgnored private var secrets = TogetherKeys()
  private(set) var stage = Stage.none
  private(set) var isOffline = false
  var trouble: String?
  /// Words that came but could not be opened.
  private(set) var unread = 0
  @ObservationIgnored var link: () -> Link? = { nil }
  @ObservationIgnored private var isLoaded = false
  @ObservationIgnored private var isRunning = false
  @ObservationIgnored private var isAnswering = false
  /// Something that came could not be written down.
  @ObservationIgnored private var isStuck = false
  /// What the other sees above everything shared.
  var myName = UserDefaults.standard.string(forKey: "myName") ?? "" {
    didSet { UserDefaults.standard.set(myName, forKey: "myName") }
  }

  init() { load() }
  private func load() {
    guard !isLoaded, let secrets = Safe.read(TogetherKeys.self) else { return }
    let url = file("together")
    guard FileManager.default.fileExists(atPath: url.path) else {
      (self.secrets, isLoaded) = (secrets, true); return
    }
    guard let data = try? Data(contentsOf: url),
      let stored = try? JSONDecoder().decode(TogetherFile.self, from: data)
    else { return }
    (self.secrets, self.stored, isLoaded) = (secrets, stored, true)
  }
  private func store() { if isLoaded { save(stored, "together") } }
  func change(_ make: (inout TogetherFile) -> Void) { make(&stored); store() }
  private func storeTogetherKeys() {
    if isLoaded, !Safe.save(secrets) { stage = .failed(String(localized: .sharingKeyNotSaved)) }
  }

  // MARK: What the screens ask

  var companions: [Companion] { stored.companions.filter { !$0.isGone } }
  func companion(_ id: Companion.ID) -> Companion? {
    stored.companions.first { $0.id == id }
  }
  /// With people, or with any number of agents, and never with both: what a person put in would go to the agents too.
  /// What someone else only shows is not among them.
  func spaces(of project: UUID?) -> [SharedProject] {
    stored.spaces.filter { $0.project == project && !$0.isEnded && !$0.isSeen }
  }
  /// The one it is used with.
  func person(of project: UUID?) -> Companion? {
    project.flatMap { stored.shown($0).first { $0.access == .edit } }.flatMap {
      companion($0.companion)
    }
  }
  /// Taken up from someone else, who alone says who sees it.
  func isTheirs(_ project: UUID?) -> Bool {
    spaces(of: project).contains { !$0.isHosted && companion($0.companion)?.agent == nil }
  }
  /// Nobody sees it, and nobody who connects later will.
  func isFree(_ project: UUID) -> Bool { stored.wish(project).range == .nobody }
  /// The agents it is shown to, the first let in first.
  func agents(of project: UUID?) -> [Companion] {
    spaces(of: project).compactMap { companion($0.companion) }.filter { $0.agent != nil }.sorted {
      $0.at < $1.at
    }
  }
  func talkApps(seeing item: UUID, in project: UUID) -> [TalkApp] {
    stored.talkApps(seeing: item, in: project)
  }
  /// Whoever else sees it, in words.
  func partner(of project: UUID?) -> String? {
    guard let project else { return nil }
    if isTheirs(project), let person = person(of: project) {
      return audience(project).isEmpty
        ? person.name : String(localized: .seenTheirsToo(person.name))
    }
    let shown = stored.shown(project)
    if !shown.isEmpty { return names(shown.map(\.companion)) }
    var names: [String] = []
    for agent in agents(of: project) where !names.contains(agent.name) { names.append(agent.name) }
    return names.isEmpty ? nil : names.formatted(.list(type: .and))
  }
  /// Those who see it, or whose it is.
  func faces(of id: UUID) -> [String] {
    stored.shown(id).compactMap { companion($0.companion)?.name }
      + (isTheirs(id) ? audience(id) : [])
  }
  /// Those who see a pocket, or whose it is, when others only show it.
  func faces(of pocket: Pocket) -> [String] {
    if let seen = fromOthers.first(where: { $0.id == pocket.id }) {
      return companion(seen.companion).map { [$0.name] } ?? []
    }
    return UUID(uuidString: pocket.id).map { faces(of: $0) } ?? []
  }
  /// Whether others see what goes in. So it is taken while the list of them can't be read.
  func isSeen(_ id: UUID) -> Bool {
    // It could not be read before the first unlock after a restart.
    load()
    return !isLoaded || partner(of: id) != nil
  }
  func names(_ ids: [Companion.ID]) -> String {
    people.filter { ids.contains($0.id) }.map(\.name).formatted(.list(type: .and))
  }
  var people: [Companion] { companions.filter { $0.agent == nil } }
  var agents: [Companion] { companions.filter { $0.agent != nil } }
  func projects(with companion: Companion) -> [Project] {
    stored.spaces.filter { $0.companion == companion.id && !$0.isEnded && !$0.isSeen }.compactMap {
      Projects.shared.project($0.project)
    }
  }
  /// What the other can see of this person's, apart from what the two use together.
  func things(with companion: Companion, _ access: Access) -> [String] {
    stored.spaces.filter {
      $0.companion == companion.id && !$0.isEnded && !$0.isSeen && $0.access == access
    }.compactMap { thing($0.project)?.name }
  }
  /// The others someone else shows it to, as they told the one who uses it with them.
  func audience(_ project: UUID) -> [String] {
    stored.shown(project).first { !$0.isHosted }.flatMap {
      $0.replica.text($0.isBook == true ? "book" : "project", Outgoing.audience)
    }?.split(separator: "\n").map(String.init) ?? []
  }
  /// The people who see one thing, or none when it is the person's alone.
  func seers(of item: UUID, in project: UUID) -> String? {
    if isTheirs(project) { return isHidden(item, in: project) ? nil : partner(of: project) }
    let ids = stored.seers(of: item, in: project)
    return ids.isEmpty ? nil : names(ids)
  }

  /// The same for a plan or a to-do, which agents never see.
  func seers(ofPlan plan: UUID, for kept: UUID?, in project: UUID) -> String? {
    if isTheirs(project) { return seers(of: plan, in: project) }
    let ids = stored.seers(ofPlan: plan, for: kept, in: project)
    return ids.isEmpty ? nil : names(ids)
  }
  func isSeenByPeople(_ project: UUID) -> Bool { !stored.shown(project).isEmpty }

  /// Those who only see it, as far as this iPhone was told.
  func viewers(of id: UUID) -> [String] {
    isTheirs(id)
      ? audience(id)
      : stored.shown(id).filter { $0.access == .view }.compactMap { companion($0.companion)?.name }
  }

  /// What others show this person.
  var fromOthers: [Seen] {
    stored.spaces.compactMap { space in
      Seen(
        space, nameless: KeptItem.nameless, me: String(localized: .splitMe), name: myName)
    }
  }

  /// Who put it in, when that was not the person.
  func giver(of item: UUID, in project: Project.ID?) -> String? {
    spaces(of: project).lazy.compactMap { space in
      guard
        let by = space.replica.text("item:\(item)", "by")
          ?? space.replica.text("plan:\(item)", "by")
          ?? space.replica.text("entry:\(item)", "by"), by != space.replica.me
      else { return nil }
      return self.companion(space.companion)?.name
    }.first
  }
  func isHidden(_ item: UUID, in project: UUID?) -> Bool {
    guard let project, agents(of: project).isEmpty, !isTheirs(project) else {
      return spaces(of: project).contains { $0.hidden.contains(item) }
    }
    return !stored.shown(project).isEmpty && stored.seers(of: item, in: project).isEmpty
  }
  /// Gives the way back to just what was seen before.
  @discardableResult func hide(_ item: UUID, _ isHidden: Bool, in project: UUID) -> () -> Void {
    guard isLoaded else { return {} }
    let before = stored.before(project)
    stored.hide(item, isHidden, in: project)
    settle()
    return { [self] in
      stored.goBack(to: before, of: item, in: project); settle()
    }
  }
  func likes(_ item: UUID, in project: Project.ID?) -> (mine: Bool, theirs: Bool) {
    guard let project, let space = stored.shown(project).first(where: { $0.access == .edit })
    else { return (false, false) }
    let who = space.replica.fields("item:\(item)").keys.filter { $0.hasPrefix("like.") }
    return (
      who.contains("like.\(space.replica.me)"), who.contains { $0 != "like.\(space.replica.me)" }
    )
  }
  func like(_ item: UUID, in project: Project.ID) {
    let isLiked = likes(item, in: project).mine
    guard isLoaded,
      let index = stored.spaces.firstIndex(where: {
        $0.project == project && !$0.isEnded && $0.access == .edit
      }),
      let change = stored.spaces[index].replica.set(
        "item:\(item)", ["like.\(stored.spaces[index].replica.me)": isLiked ? nil : "1"])
    else { return }
    stored.spaces[index].outbox.append(.init(change: change))
    settle()
  }
  private func settle() {
    store()
    Task { await sync() }
  }

  // MARK: Who sees it

  /// A project or a notebook, of which one says who sees it.
  struct Thing: Identifiable, Equatable {
    let id: UUID
    var name: String
    var isBook = false
    init(_ project: Project) { (id, name) = (project.id, project.name) }
    init(_ book: Notebook) { (id, name, isBook) = (book.id, book.name, true) }
    var parts: Set<UUID> {
      if isBook {
        return Set(Notebooks.shared.book(id).map { Notebooks.shared.entries($0).map(\.id) } ?? [])
      }
      return Set(
        Projects.shared.items(id).map(\.id)
          + Now.shared.arrivals.filter { $0.project == id }.map(\.id))
    }
  }
  func thing(_ id: UUID) -> Thing? {
    Projects.shared.project(id).map(Thing.init) ?? Notebooks.shared.book(id).map(Thing.init)
  }
  func wish(_ id: UUID) -> Wish { stored.wish(id) }
  /// How many things those it is shown to see at once, or someone new does.
  func count(_ thing: Thing) -> Int {
    outgoing(
      SharedProject(
        id: "", companion: "", project: thing.id,
        hidden: stored.audience(thing.id).onlyMe, isMade: false,
        isHosted: true, isBook: thing.isBook ? true : nil))?.count ?? 0
  }
  /// Makes it so, and gives the way back. The keys are kept before anything is sent.
  func publish(_ thing: Thing, to wish: Wish) -> (() -> Void)? {
    guard isLoaded, agents(of: thing.id).isEmpty, !isTheirs(thing.id) else { return nil }
    let before = stored.before(thing.id)
    var new = stored
    let keys = new.publish(
      thing.id, called: thing.name, isBook: thing.isBook, to: wish)
    guard keep(keys) else { return nil }
    stored = new
    settle()
    return { [self] in
      var old = stored
      let keys = old.goBack(
        to: before, thing.id, called: thing.name, isBook: thing.isBook)
      guard keep(keys) else { return }
      stored = old
      settle()
    }
  }
  private func keep(_ keys: [String: SealingKey]) -> Bool {
    guard !keys.isEmpty else { return true }
    let before = secrets
    secrets.keys.merge(keys) { $1 }
    guard Safe.save(secrets) else {
      secrets = before
      trouble = String(localized: .sharingKeyNotSaved)
      return false
    }
    return true
  }
  /// The keys of conversations lie with those of what is shared.
  func key(ofRoom id: String) -> SealingKey? { secrets.keys[id] }
  func keep(_ key: SealingKey, ofRoom id: String) -> Bool { isLoaded && keep([id: key]) }
  func forget(keyOfRoom id: String) { secrets.keys[id] = nil; storeTogetherKeys() }
  /// Leaves word for someone that they are asked into a conversation.
  func leave(_ invite: RoomInvite, for id: Companion.ID) {
    guard let index = stored.companions.firstIndex(where: { $0.id == id && !$0.isGone }) else {
      return
    }
    stored.companions[index].invites = (stored.companions[index].invites ?? []) + [invite]
    store()
  }
  /// What the others don't have yet, or still have, while the iPhone is offline.
  func late(_ id: UUID) -> [String] {
    guard isOffline else { return [] }
    let still = stored.stillSeeing(id, .view), using = stored.stillSeeing(id, .edit),
      yet = stored.notReached(id)
    return [
      still.isEmpty ? nil : String(localized: .audienceStillSeen(names(still))),
      using.isEmpty ? nil : String(localized: .audienceStillUsed(names(using))),
      yet.isEmpty ? nil : String(localized: .audienceNotReached(names(yet))),
    ].compactMap(\.self)
  }
  /// The same, and what there is no room for.
  func waits(_ id: UUID) -> [String] {
    let isWaiting = spaces(of: id).contains { !$0.picturesYetToLend.isEmpty }
    return late(id) + (carrier.isFull && isWaiting ? [String(localized: .audienceFull)] : [])
  }
  /// Those who still have one thing that was hidden from them, while the iPhone is offline.
  func late(_ item: UUID, in id: UUID) -> String? {
    let still = isOffline ? stored.stillSeeing(item, in: id) : []
    return still.isEmpty ? nil : String(localized: .audienceStillSeen(names(still)))
  }
  /// What someone new would see at once.
  var forEveryone: [Thing] {
    (stored.audiences ?? []).filter(\.isForAll).compactMap { thing($0.id) }
  }
  func show(next things: [UUID]) { stored.showsNext = things; store() }

  /// To an agent. People are shown things through `publish`.
  func share(_ project: Project, with companion: Companion) {
    guard isLoaded,
      companion.agent != nil, isFree(project.id),
      !spaces(of: project.id).contains(where: { $0.companion == companion.id }),
      let index = stored.companions.firstIndex(where: { $0.id == companion.id })
    else { return }
    let key = SealingKey(), id = freshID()
    secrets.keys[id] = key
    storeTogetherKeys()
    var space = SharedProject(
      id: id, companion: companion.id, project: project.id, isMade: false, isHosted: true)
    // Kept to themself from one agent, a thing is kept from the next as well.
    space.hidden = spaces(of: project.id).reduce(into: stored.audience(project.id).onlyMe) {
      $0.formUnion($1.hidden)
    }
    stored.spaces.append(space)
    stored.companions[index].outbox.append(
      .init(space: id, key: key, project: project.id, name: project.name))
    store()
    Task { await sync() }
  }
  /// Both keep what there is; nothing more goes between them.
  func stop(_ project: Project.ID, with companion: Companion.ID? = nil) {
    for index in stored.spaces.indices
    where stored.spaces[index].project == project && !stored.spaces[index].isEnded
      && !stored.spaces[index].isSeen
      && (companion == nil || stored.spaces[index].companion == companion)
    { stored.leave(stored.spaces[index].id) }
    store()
    Task { await sync() }
  }
  func part(from companion: Companion) {
    for index in stored.spaces.indices
    where stored.spaces[index].companion == companion.id && !stored.spaces[index].isEnded {
      stored.end(stored.spaces[index].id)
    }
    guard let index = stored.companions.firstIndex(where: { $0.id == companion.id }) else { return }
    (stored.companions[index].isGone, stored.companions[index].outbox) = (true, [])
    stored.leaving.append(companion.id)
    store()
    Task { await sync() }
  }
  // MARK: Outside agents

  struct Caller: Decodable, Equatable {
    var name: String, host: String, isVerified: Bool, isLocal: Bool
  }
  func caller(_ code: AgentCode) async throws(Link.Failure) -> Caller {
    guard isLoaded, let link = link() else { throw .refused(401) }
    return try await link.read("agents/\(code.door)", as: Caller.self)
  }
  /// The person's yes, and what the agent is shown. It opens nothing else.
  func letIn(_ code: AgentCode, as name: String, _ projects: [Project], canWrite: Bool)
    async throws(Link.Failure)
  {
    guard isLoaded, let link = link(), let note = try? code.note() else { throw .refused(401) }
    struct LetIn: Encodable { var space: String, note: String, canWrite: Bool }
    // Kept first: an answer that got lost must not leave the agent with a way in that the person can't see or end.
    secrets.keys[code.space] = code.key
    storeTogetherKeys()
    if !stored.companions.contains(where: { $0.id == code.space }) {
      stored.companions.append(.init(id: code.space, name: name, agent: .init(canWrite: canWrite)));
      store()
    }
    do {
      try await link.call(
        "PUT", "agents/\(code.door)", LetIn(space: code.space, note: note, canWrite: canWrite))
    } catch {
      // Said once before, a yes may have let it in although this one is refused: only once the way in is gone is it off the list.
      if case .refused = error {
        var isGone = true
        do { try await link.call("DELETE", "spaces/\(code.space)") } catch {
          if case .refused(404) = error { isGone = true } else { isGone = false }
        }
        if isGone { stored.companions.removeAll { $0.id == code.space }; store() }
      }
      throw error
    }
    guard let companion = stored.companions.first(where: { $0.id == code.space }) else { return }
    projects.forEach { share($0, with: companion) }
  }
  /// Takes back what an agent did, and leaves what the person changed since.
  func undo(_ deeds: [Deed]) {
    for deed in deeds.reversed() {
      guard let undo = deed.undo, let id = deed.item,
        let item = Bag.shared.items.first(where: { $0.id == id })
      else { continue }
      guard let before = undo.before else { Bag.shared.remove(item); continue }
      var fields = item.shared(nameless: KeptItem.nameless).compactMapValues(\.self)
      // Whatever was changed again since, by the person or by another agent, stays.
      for field in undo.changed where undo.after == nil || undo.after?[field] == fields[field] {
        fields[field] = before[field]
      }
      Bag.shared.alter(id) {
        $0.become(fields, in: deed.project, nameless: KeptItem.nameless) { _ in false }
      }
    }
    Projects.shared.see(deeds)
    Task { await sync() }
  }

  // MARK: Meeting

  func invite() async {
    guard isLoaded, let link = link() else {
      stage = .failed(String(localized: .sharingNeedsSignIn)); return
    }
    let host = Host(name: myName)
    do {
      try await link.call("POST", "meetings", ["id": host.invitation.id, "note": host.note()])
      (secrets.host, secrets.guest, secrets.bond) = (host, nil, nil)
      storeTogetherKeys()
      stage = .showing(host.invitation.link, until: .now.addingTimeInterval(600))
    } catch { stage = .failed(Self.trouble) }
  }
  func opened(_ url: URL) async {
    guard let invitation = Invitation(link: url) else { return }
    if let host = secrets.host, host.invitation == invitation {
      stage = .failed(String(localized: .sharingOwnCode)); return
    }
    guard isLoaded, let link = link() else {
      stage = .failed(String(localized: .sharingNeedsSignIn)); return
    }
    stage = .reading
    do {
      let meeting = try await link.read("meetings/\(invitation.id)", as: Link.Meeting.self)
      guard meeting.guest == nil else {
        stage = .failed(String(localized: .sharingCodeTaken)); return
      }
      let guest = try Guest(invitation, host: meeting.host)
      (secrets.guest, secrets.host, secrets.bond) = (guest, nil, nil)
      stage = .invited(by: guest.hostName)
    } catch Link.Failure.refused(404) {
      stage = .failed(String(localized: .sharingCodeOver))
    } catch { stage = .failed(Self.trouble) }
  }
  /// The guest's yes.
  func accept() async {
    guard let guest = secrets.guest, let link = link(), !isAnswering else { return }
    isAnswering = true
    defer { isAnswering = false }
    // Known to be mine before it is sent, or an answer that got lost could not be taken up again.
    storeTogetherKeys()
    do {
      try await link.call(
        "PUT", "meetings/\(guest.invitation.id)/guest", ["note": guest.note(name: myName)])
      stage = .waiting(name: guest.hostName, pictures: [])
    } catch Link.Failure.refused { stage = .failed(String(localized: .sharingCodeInvalid)) } catch {
      stage = .failed(Self.trouble)
    }
  }
  /// The host's yes, after the pictures were seen to be the same.
  func agree() async {
    guard let host = secrets.host, let bond = secrets.bond, let link = link(), !isAnswering else {
      return
    }
    isAnswering = true
    defer { isAnswering = false }
    do {
      try await link.call("PUT", "meetings/\(host.invitation.id)/space", ["space": bond.space])
      connect(bond)
    } catch { stage = .failed(Self.trouble) }
  }
  func refuse() async {
    let id = secrets.host?.invitation.id ?? secrets.guest?.invitation.id
    (secrets.host, secrets.guest, secrets.bond, stage) = (nil, nil, nil, .none)
    storeTogetherKeys()
    if let id, let link = link() { _ = try? await link.call("DELETE", "meetings/\(id)") }
  }
  func seen() { stage = .none }
  private func connect(_ bond: Bond) {
    secrets.keys[bond.space] = bond.key
    (secrets.host, secrets.guest, secrets.bond) = (nil, nil, nil)
    storeTogetherKeys()
    if !stored.companions.contains(where: { $0.id == bond.space }) {
      stored.companions.append(.init(id: bond.space, name: bond.name))
      var new = stored
      let keys = new.welcome(bond.space) { [self] in thing($0).map { ($0.name, $0.isBook) } }
      if keep(keys) { stored = new } else { stored.showsNext = nil }
    }
    settle()
    stage = .connected(name: bond.name)
  }
  private static let trouble = String(localized: .sharingOffline)

  var isMeeting: Bool { secrets.host != nil || (secrets.guest != nil && stage != .reading) }
  /// Looks how far the other has come.
  func meet() async {
    guard isLoaded, !isAnswering, let link = link() else { return }
    if let host = secrets.host {
      if case .checking = stage { return }
      do {
        let meeting = try await link.read("meetings/\(host.invitation.id)", as: Link.Meeting.self)
        guard secrets.host?.invitation == host.invitation, let note = meeting.guest else { return }
        let bond = try host.bond(guest: note)
        try await link.call(
          "PUT", "meetings/\(host.invitation.id)/opening", ["note": host.opening()])
        guard secrets.host?.invitation == host.invitation else { return }
        secrets.bond = bond
        stage = .checking(bond)
      } catch Link.Failure.refused(404) {
        giveUp(String(localized: .sharingCodeTimedOut))
      } catch is Unreadable { giveUp(String(localized: .sharingUnreadable)) } catch {}
    } else if let guest = secrets.guest {
      if case .invited = stage { return }
      do {
        let meeting = try await link.read("meetings/\(guest.invitation.id)", as: Link.Meeting.self)
        guard secrets.guest?.invitation == guest.invitation, let opening = meeting.opening else {
          return
        }
        let bond = try guest.bond(opening: opening)
        if secrets.bond != bond { secrets.bond = bond; storeTogetherKeys() }
        if meeting.space == bond.space {
          connect(bond); _ = try? await link.call("DELETE", "meetings/\(guest.invitation.id)")
        } else {
          stage = .waiting(name: bond.name, pictures: bond.pictures)
        }
      } catch Link.Failure.refused(404) {
        // The meeting is over. The host may have said yes just before.
        if let bond = secrets.bond,
          (try? await link.read("spaces/\(bond.space)/entries", as: Link.Entries.self)) != nil
        {
          connect(bond)
        } else {
          giveUp(String(localized: .sharingNotConnected))
        }
      } catch is Unreadable { giveUp(String(localized: .sharingNotVerified)) } catch {}
    }
  }
  private func giveUp(_ words: String) {
    (secrets.host, secrets.guest, secrets.bond, stage) = (nil, nil, nil, .failed(words));
    storeTogetherKeys()
  }

  // MARK: Keeping the same

  /// Until whatever goes between them now is done with.
  func reach() async {
    await sync()
    while isRunning { try? await Task.sleep(for: .milliseconds(100)) }
  }
  func sync() async {
    load()
    guard isLoaded, !isRunning, let link = link(), Bag.shared.isReady, Projects.shared.isReady,
      Now.shared.isReady, Notebooks.shared.isReady
    else { return }
    isRunning = true
    defer { isRunning = false }
    bringBack()
    showAll()
    beginOwnWords()
    do {
      try await leave(stored.leavingFirst, link)
      for space in stored.spaces where !space.isMade && !space.isEnded {
        struct New: Encodable { var id: String, like: String, isViewing: Bool? }
        do {
          try await link.call(
            "POST", "spaces",
            New(id: space.id, like: space.companion, isViewing: space.isViewing))
        } catch .refused(let status) where [404, 409, 410].contains(status) {
          // The other is no longer there, which the word between the two tells. The rest goes on.
          stored.end(space.id, byOther: true)
          store()
          continue
        }
        if let index = index(space.id) { stored.spaces[index].isMade = true; store() }
      }
      for companion in stored.companions where !companion.isGone {
        try await talk(companion.id, link)
      }
      try await leave(stored.leaving, link)
      for space in stored.spaces where space.isMade && !space.isEnded {
        // Too much for the server, one is left as it is. The rest goes on.
        do { try await even(space.id, link) } catch .refused(let status)
          where [400, 409, 413].contains(status)
        {}
      }
      // What one agent put in goes on to the others it is shown to.
      for space in stored.spaces
      where space.isMade && !space.isEnded && spaces(of: space.project).count > 1 {
        do { try await even(space.id, link) } catch .refused(let status)
          where [400, 409, 413].contains(status)
        {}
      }
      isOffline = false
      Task { await carry(link) }
    } catch { isOffline = true }
  }
  private func leave(_ spaces: [String], _ link: Link) async throws(Link.Failure) {
    for id in spaces {
      try await lastWords(id, link)
      // Left the next time, once the pictures are here too. They come after the words, and hold nothing up.
      if hasPicturesToCome(id) { continue }
      do { try await link.call("DELETE", "spaces/\(id)") } catch .refused(404) {}
      stored.leaving.removeAll { $0 == id }
      store()
    }
  }
  func index(_ id: String) -> Int? { stored.spaces.firstIndex { $0.id == id } }
  private func send(_ sealed: [(id: String, sealed: String)], to space: String, _ link: Link)
    async throws(Link.Failure)
  {
    try await link.call(
      "POST", "spaces/\(space)/entries",
      ["entries": sealed.map { ["id": $0.id, "sealed": $0.sealed] }])
  }

  /// Word between the two: so far, only which projects are shared.
  private func talk(_ id: Companion.ID, _ link: Link) async throws(Link.Failure) {
    guard let key = secrets.keys[id],
      let companion = stored.companions.first(where: { $0.id == id })
    else { return }
    do {
      let waiting = companion.outbox.filter { offer in
        stored.spaces.contains { $0.id == offer.space && $0.isMade }
      }
      if !waiting.isEmpty {
        try await send(
          waiting.compactMap { offer in
            (try? key.seal(offer, at: "space \(id)")).map { (offer.id, $0) }
          }, to: id, link)
        if let index = stored.companions.firstIndex(where: { $0.id == id }) {
          stored.companions[index].outbox.removeAll { sent in waiting.contains { $0.id == sent.id }
          }; store()
        }
      }
      let invites = companion.invites ?? []
      if !invites.isEmpty {
        try await send(
          invites.compactMap { invite in
            (try? key.seal(invite, at: "space \(id)")).map { (invite.id, $0) }
          }, to: id, link)
        if let index = stored.companions.firstIndex(where: { $0.id == id }) {
          stored.companions[index].invites?.removeAll { sent in
            invites.contains { $0.id == sent.id }
          }
          store()
        }
      }
      let came = try await link.read(
        "spaces/\(id)/entries?after=\(companion.seen)", as: Link.Entries.self)
      for entry in came.entries {
        if !entry.isMine {
          if let offer = try? key.open(entry.sealed, at: "space \(id)", as: Companion.Offer.self) {
            take(offer, from: id)
          } else if companion.agent == nil,
            let invite = try? key.open(entry.sealed, at: "space \(id)", as: RoomInvite.self)
          {
            Rooms.shared.take(invite, from: companion)
          } else {
            unread += 1
          }
        }
        if let index = stored.companions.firstIndex(where: { $0.id == id }) {
          stored.companions[index].seen = entry.seq
        }
      }
      if !came.entries.isEmpty { store() }
      if came.isEnded { depart(id) }
    } catch .refused(404), .refused(410) { depart(id) }
  }
  private func depart(_ id: Companion.ID) {
    guard let index = stored.companions.firstIndex(where: { $0.id == id && !$0.isGone }) else {
      return
    }
    (stored.companions[index].isGone, stored.companions[index].outbox) = (true, [])
    stored.leaving.append(id)
    store()
  }
  private func take(_ offer: Companion.Offer, from companion: Companion.ID) {
    guard index(offer.space) == nil, let who = self.companion(companion), who.agent == nil else {
      return
    }
    let wasUsed = person(of: offer.project)?.id == companion
    guard stored.join(offer, from: companion, here: thing(offer.project)?.parts) != nil else {
      return
    }
    secrets.keys[offer.space] = offer.key
    storeTogetherKeys()
    if offer.isViewing == true, wasUsed { tellStopped(offer.project, by: who.name) }
  }
  /// Makes the project or the notebook that was offered, once something of it is there.
  private func open(_ space: SharedProject) {
    let name = space.name ?? ""
    if space.isSeen || thing(space.project) != nil {
      return
    } else if space.isBook == true {
      Notebooks.shared.make(Notebook(id: space.project, name: name, isMoney: false))
    } else {
      Projects.shared.put(Project(id: space.project, name: name))
    }
  }
  private func tellStopped(_ project: UUID, by name: String) {
    guard let project = Projects.shared.project(project) else { return }
    Projects.shared.did(
      Deed(
        project: project.id, words: String(localized: .newsStopped(name, project.name)), by: name,
        sign: .gone))
  }

  /// Sends what changed here, then takes in what changed there.
  private func even(_ id: String, _ link: Link) async throws(Link.Failure) {
    guard let key = secrets.keys[id] else { return }
    do {
      while true {
        // Each time, so that what was hidden since is not among it.
        notice(id)
        let posts = index(id).map { Array(stored.spaces[$0].outbox.prefix(50)) } ?? []
        if posts.isEmpty { break }
        var room = Self.most, batch: [(id: String, sealed: String)] = [], done: Set<String> = []
        for post in posts {
          if let sealed = try? key.seal(post.change, at: "space \(id)") {
            room -= sealed.utf8.count
            if room < 0, !batch.isEmpty { break }
            batch.append((post.id, sealed))
          }
          // One that can't be sealed never could be sent.
          done.insert(post.id)
        }
        if !batch.isEmpty { try await send(batch, to: id, link) }
        guard let index = index(id) else { return }
        stored.spaces[index].outbox.removeAll { done.contains($0.id) }
        store()
      }
      while let seen = index(id).map({ stored.spaces[$0].seen }) {
        let came = try await link.read("spaces/\(id)/entries?after=\(seen)", as: Link.Entries.self)
        // Whatever the person did while it was on its way comes first, or it would be taken for the other's.
        notice(id)
        guard let index = index(id), !stored.spaces[index].isEnded else { return }
        if stored.spaces[index].isUnopened {
          // Taken back before it was ever opened here, it is not this person's to keep.
          if came.isEnded { stored.end(id, byOther: true); store(); return }
          if !came.entries.isEmpty { open(stored.spaces[index]) }
        }
        let mayWrite = companion(stored.spaces[index].companion)?.agent?.canWrite ?? true
        take(mayWrite ? changes(came, key, id) : [], into: index, isFirst: seen == 0)
        if let last = came.entries.last { stored.spaces[index].seen = last.seq; store() }
        if came.isEnded, !came.hasMore { ended(index); return }
        if !came.hasMore { return }
      }
    } catch .refused(404), .refused(410) { if let index = index(id) { ended(index) } }
  }
  /// As much as goes to the server at once, with room to spare.
  private static let most = 800_000
  private func changes(_ came: Link.Entries, _ key: SealingKey, _ id: String) -> [Change] {
    came.entries.filter { !$0.isMine }.compactMap { entry in
      if let change = try? key.open(entry.sealed, at: "space \(id)", as: Change.self) {
        return change
      }
      unread += 1
      return nil
    }
  }
  /// What the other put in before they knew it was over stays with this person, as what came before it does.
  private func lastWords(_ id: String, _ link: Link) async throws(Link.Failure) {
    guard let key = secrets.keys[id], let index = index(id), stored.spaces[index].isMade,
      stored.spaces[index].access == .edit, !stored.spaces[index].isUnopened,
      companion(stored.spaces[index].companion)?.agent == nil,
      let there = outgoing(stored.spaces[index])
    else { return }
    // What this person did comes first, and goes nowhere.
    there.tell(&stored.spaces[index], others: [])
    stored.spaces[index].outbox = []
    do {
      while let index = self.index(id) {
        let came = try await link.read(
          "spaces/\(id)/entries?after=\(stored.spaces[index].seen)", as: Link.Entries.self)
        guard let index = self.index(id) else { return }
        take(changes(came, key, id), into: index, isFirst: false)
        guard let last = came.entries.last else { return }
        stored.spaces[index].seen = last.seq
        store()
        if !came.hasMore { return }
      }
    } catch .refused(let status) where status < 500 {}
  }
  private func ended(_ index: Int) {
    guard !stored.spaces[index].isEnded else { return }
    let space = stored.spaces[index]
    stored.end(space.id, byOther: true)
    store()
    if space.access == .edit {
      tellStopped(space.project, by: companion(space.companion)?.name ?? "")
    }
  }

  /// Writes down what the person changed since the last time.
  private func notice(_ id: String) {
    guard let index = index(id), !stored.spaces[index].isEnded, !stored.spaces[index].isSeen else {
      return
    }
    prepare(for: stored.spaces[index])
    var space = stored.spaces[index]
    guard let there = outgoing(space) else {
      if !space.isUnopened { stored.end(id); store() }
      return
    }
    let others = stored.shown(space.project).filter { $0.id != id }.map(\.companion)
    guard there.tell(&space, others: people.filter { others.contains($0.id) }.map(\.name)) else {
      return
    }
    stored.spaces[index] = space
    store()
  }
  /// What the other is to have. Nothing when the thing itself is gone.
  private func outgoing(_ space: SharedProject) -> Outgoing? {
    if space.isBook == true {
      return Notebooks.shared.book(space.project).map {
        Outgoing(
          $0, Notebooks.shared.entries($0).reversed(), to: space, mine: Self.mine, name: myName,
          pictures: stored.pictures ?? [])
      }
    }
    // In the order they were gathered, so that they line up the same over there.
    return Projects.shared.project(space.project).map {
      Outgoing(
        $0, Projects.shared.items($0.id).reversed(), Now.shared.arrivals, to: space,
        isForAgent: companion(space.companion)?.agent != nil, nameless: KeptItem.nameless,
        pictures: stored.pictures ?? []
      ) { Articles.shared.words(on: $0, isBehind: space.isBehind == true) }
    }
  }
  /// What the person themself is called when a receipt is split, whichever language it was split in.
  private static let mine: Set<String> = ["自分", "Me"]

  private func take(_ changes: [Change], into index: Int, isFirst: Bool) {
    guard !changes.isEmpty else { return }
    let old = stored.spaces[index].replica.items.mapValues { $0.compactMapValues(\.text) }
    var space = stored.spaces[index],
      touched: [(item: String, fields: Set<String>, isNew: Bool)] = []
    space.beginWriters()
    for change in changes {
      let (fields, isNew) = space.take(change)
      if let old = touched.firstIndex(where: { $0.item == change.item }) {
        touched[old].fields.formUnion(fields); touched[old].isNew = touched[old].isNew || isNew
      } else if !fields.isEmpty {
        touched.append((change.item, fields, isNew))
      }
    }
    for touch in touched {
      guard let id = SharedProject.thing(touch.item) else { continue }
      space.noteWriters(on: id, here: Set(Articles.shared.article(on: id).pieces.map(\.id)))
    }
    // Kept before the things themselves, so that being stopped in between never sends them back as the person's own.
    if !space.isSeen { space.isBehind = true }
    stored.spaces[index] = space
    store()
    if space.isSeen { return }
    defer { caughtUp(space.id) }
    if space.isBook == true {
      // The fields come before what is written in them.
      for touch in touched.sorted(by: { $0.item == "book" && $1.item != "book" }) {
        write(touch.item, space)
      }
      return
    }
    let companion = stored.companions.first { $0.id == space.companion },
      name = companion?.name ?? "", isAgent = companion?.agent != nil
    var news: [Deed] = []
    // The things a plan is about come before it.
    for touch in touched.filter({ !$0.item.hasPrefix("plan:") })
      + touched.filter({ $0.item.hasPrefix("plan:") })
    {
      // To give a memo another place is no news.
      let changed = touch.fields.filter {
        !OwnWords.isMoved(
          $0, from: old[touch.item]?[$0], to: space.replica.text(touch.item, $0))
      }
      guard var deed = bring(touch.item, changed, touch.isNew, space, name) else { continue }
      if isAgent, touch.item.hasPrefix("item:") {
        deed.undo = .init(
          before: touch.isNew ? nil : old[touch.item], changed: touch.fields.sorted(),
          after: space.replica.fields(touch.item))
      }
      news.append(deed)
    }
    guard let project = Projects.shared.project(space.project) else { return }
    if isFirst, !space.isHosted {
      let count = Projects.shared.items(project.id).count
      Projects.shared.did(
        Deed(
          project: project.id, words: String(localized: .newsMet(name, project.name)),
          note: count == 0
            ? String(localized: .newsMetEmpty) : String(localized: .newsMetCount(count)), by: name,
          sign: .met))
    } else {
      news.forEach(Projects.shared.did)
    }
  }

  private func caughtUp(_ id: String) {
    // Tried again before anything more is told, or it would be told as taken off.
    if isStuck { isStuck = false; return }
    guard let index = index(id) else { return }
    stored.spaces[index].isBehind = nil
    store()
  }
  /// Set when a file with things in it could not be read.
  static let lost = "restoresShared"
  /// Makes the things here what the replicas say before anything is told from them: all that was being written when the
  /// app was stopped, and whatever is missing since a file was set aside.
  private func bringBack() {
    let isLost = UserDefaults.standard.bool(forKey: Self.lost)
    for space in stored.spaces where !space.isEnded && !space.isSeen {
      guard isLost || space.isBehind == true else { continue }
      let whole = space.isBook == true ? "book" : "project"
      let items = space.replica.items.keys.sorted()
      let isKnown = items.contains(whole)
      if isKnown, space.isBook == true, Notebooks.shared.book(space.project) == nil {
        Notebooks.shared.make(
          Notebook(
            id: space.project, name: space.replica.text(whole, "name") ?? "", isMoney: false))
      } else if isKnown, space.isBook != true, Projects.shared.project(space.project) == nil {
        Projects.shared.put(
          Project(id: space.project, name: space.replica.text(whole, "name") ?? ""))
      }
      // The whole comes before what is in it, and things before the plans about them.
      for item in [whole] + items.filter({ $0 != whole }) where items.contains(item) {
        let id = UUID(uuidString: String(item.drop { $0 != ":" }.dropFirst()))
        if let id, space.hidden.contains(id) { continue }
        // Kept from the other, it is gone over there alone.
        if space.replica.isGone(item), !space.replica.isGoneByOther(item) { continue }
        if space.isBehind != true, id.map(isHere) ?? false || space.replica.isGone(item) {
          continue
        }
        if space.isBook == true {
          write(item, space)
        } else {
          _ = bring(item, [], false, space, "")
        }
      }
      if space.isBehind == true { caughtUp(space.id) }
    }
    if isLost { UserDefaults.standard.removeObject(forKey: Self.lost) }
  }
  /// The first time this version runs, what the person has on their cards beyond the rest is held back, and what the
  /// other told of it while this iPhone could not read it is put on them.
  private func beginOwnWords() {
    guard Articles.shared.isReady else { return }
    for space in stored.spaces where space.heldBack == nil && space.isBehind != true {
      guard space.tellsOwnWords, companion(space.companion)?.agent == nil else { continue }
      let items = Projects.shared.items(space.project)
      var new = space
      new.holdBack(
        Dictionary(
          items.map { ($0.id, Articles.shared.words(on: $0)) }, uniquingKeysWith: { a, _ in a }))
      var isDone = true
      for item in items where !new.hidden.contains(item.id) {
        let names = new.ownFacts(of: item.id, on: item).sorted()
        if !names.isEmpty {
          let name = "item:\(item.id)"
          Bag.shared.alter(item.id) {
            $0.filed?.take(names, new.replica.fields(name)) {
              new.replica.items[name]?[$0]?.stamp.by != new.replica.me
            }
          }
        }
        isDone = Articles.shared.take(item.id, from: new) && isDone
      }
      guard isDone, let index = index(space.id) else { continue }
      stored.spaces[index].heldBack = new.heldBack
      store()
    }
  }
  /// Shows what an earlier version kept from those a thing is shown to. Done once.
  private func showAll() {
    guard Articles.shared.isReady, stored.audiences?.contains(where: { !$0.isAll }) == true else {
      return
    }
    stored.showAll { project in
      Dictionary(
        Projects.shared.items(project).map { ($0.id, Articles.shared.words(on: $0)) },
        uniquingKeysWith: { a, _ in a })
    }
    store()
  }
  /// Whether the one it is used with would see more once `showHeldBack` was called.
  func holdsBack(_ item: KeptItem) -> Bool {
    (item.filed?.project).flatMap(using)?.holdsBack(item.id, Articles.shared.words(on: item))
      ?? false
  }
  func showHeldBack(_ item: KeptItem) {
    guard isLoaded, let project = item.filed?.project, let space = using(project),
      let index = index(space.id)
    else { return }
    stored.spaces[index].showHeldBack(item.id)
    settle()
  }
  /// Who a project is used with sees what is on its cards beyond the rest.
  private func using(_ project: UUID) -> SharedProject? {
    stored.shown(project).first(where: \.tellsOwnWords)
  }
  /// Those who see something, but not what is on it beyond the rest.
  func seesLess(_ item: KeptItem) -> String? {
    guard let project = item.filed?.project else { return nil }
    let who = spaces(of: project).filter {
      !$0.hidden.contains(item.id)
        && !($0.tellsOwnWords && companion($0.companion)?.agent == nil)
    }.compactMap { companion($0.companion)?.name }
    return who.isEmpty ? nil : who.formatted(.list(type: .and))
  }
  /// The one it is used with, unless it is kept from them.
  func seesOwnWords(_ item: KeptItem) -> String? {
    guard let project = item.filed?.project, let space = using(project),
      !space.hidden.contains(item.id)
    else { return nil }
    return companion(space.companion)?.name
  }

  /// Who else wrote a memo, as long as the two share anything. After that it is the person's to change.
  func writer(of memo: Article.Piece.ID) -> String? { person { $0.isTheirs(memo) } }
  func writer(ofNote note: String, on id: KeptItem.ID) -> String? {
    person { $0.isTheirNote(note, on: id) }
  }
  func isTheirs(_ memo: Article.Piece.ID) -> Bool { writer(of: memo) != nil }
  private func person(_ isMeant: (SharedProject) -> Bool) -> String? {
    let live = Set(stored.spaces.filter { !$0.isEnded }.map(\.companion))
    for space in stored.spaces where live.contains(space.companion) && isMeant(space) {
      if let other = companion(space.companion), other.agent == nil { return other.name }
    }
    return nil
  }

  private func isHere(_ id: UUID) -> Bool {
    Bag.shared.items.contains { $0.id == id } || Now.shared.arrivals.contains { $0.id == id }
      || Notebooks.shared.entry(id) != nil
  }

  /// Makes a notebook and what is in it what they are there.
  private func write(_ item: String, _ space: SharedProject) {
    guard var book = Notebooks.shared.book(space.project) else { return }
    let fields = space.replica.fields(item)
    if item == "book" {
      book.become(fields)
      Notebooks.shared.change(book)
    } else if item.hasPrefix("entry:"), let id = UUID(uuidString: String(item.dropFirst(6))) {
      let old = Notebooks.shared.entry(id)
      guard old == nil || old?.notebook == book.id else { return }
      if space.replica.isGone(item) {
        if let old { Notebooks.shared.remove(old) }
        return
      }
      var entry = old ?? Entry(id: id, notebook: book.id)
      entry.become(item, of: space, in: book, me: String(localized: .splitMe), name: myName)
      Notebooks.shared.put(entry)
    }
  }

  /// Makes the thing here what it is there, and says what is new.
  private func bring(
    _ item: String, _ changed: Set<String>, _ isNew: Bool, _ space: SharedProject, _ name: String
  ) -> Deed? {
    var fields = space.replica.fields(item)
    let isAgent = companion(space.companion)?.agent != nil, isGone = space.replica.isGone(item),
      project = space.project
    if item == "project" {
      guard var mine = Projects.shared.project(project) else { return nil }
      let old = mine
      mine.name = fields["name"] ?? mine.name
      if !isAgent { mine.day = KeptItem.day(fields["day"])?.date }
      guard mine != old else { return nil }
      Projects.shared.put(mine)
      return Deed(
        project: project,
        words: mine.name != old.name
          ? String(localized: .newsRenamed(name, old.name, mine.name))
          : mine.day.map { String(localized: .newsDay(KeptItem.say($0, false))) }
            ?? String(localized: .newsDayRemoved(name)),
        by: name, sign: mine.day != old.day ? .day : .added)
    }
    guard let id = UUID(uuidString: String(item.dropFirst(5))) else { return nil }
    if item.hasPrefix("plan:") {
      let title = fields["title"] ?? "", old = Now.shared.arrivals.first { $0.id == id }
      if isGone {
        guard let old else { return nil }
        Now.shared.receive(nil, for: id)
        return Deed(
          project: project, words: String(localized: .newsPlanGone(name, title)),
          note: old.event == nil ? nil : String(localized: .newsPlanGoneNote), by: name, sign: .gone
        )
      }
      var plan = old ?? Arrival(id: id)
      plan.become(fields, in: project, isNew: old == nil)
      let starts = plan.starts
      Now.shared.receive(plan, for: id)
      if isNew {
        return Deed(
          project: project, item: plan.kept,
          words: starts.map { String(localized: .newsPlan(Arrival.say($0), title)) }
            ?? String(localized: .newsTodo(name, title)),
          by: name, plan: starts == nil ? nil : id, day: starts, sign: starts == nil ? .added : .day
        )
      }
      if changed.contains("done"), fields["done"] != nil {
        return Deed(
          project: project, words: String(localized: .newsTodoDone(title, name)), by: name,
          sign: .done)
      }
      if changed.contains("starts"), let starts {
        return Deed(
          project: project, item: plan.kept,
          words: String(localized: .newsPlanMoved(title, Arrival.say(starts))),
          note: plan.event == nil ? nil : String(localized: .newsPlanMovedNote), by: name,
          day: starts, sign: .day)
      }
      return nil
    }
    guard item.hasPrefix("item:") else { return nil }
    let old = Bag.shared.items.first { $0.id == id }
    if isGone {
      guard let old, old.filed?.project == project else { return nil }
      if space.replica.text(item, "by") == space.replica.me {
        Bag.shared.take(id, outOf: project)
      } else {
        Bag.shared.remove(old)
      }
      return Deed(
        project: project, words: String(localized: .newsItemGone(name, old.title)), by: name,
        sign: .gone)
    }
    if isAgent, let old {
      for field in Outgoing.withheld {
        fields[field] = old.shared(nameless: KeptItem.nameless)[field] ?? nil
      }
    }
    var new = old ?? KeptItem(id: id, state: .found)
    new.become(
      fields, in: project, nameless: KeptItem.nameless,
      own: isAgent ? [] : space.ownFacts(of: id, on: old)
    ) {
      space.replica.items[item]?[$0]?.stamp.by != space.replica.me
    }
    if old == nil { Bag.shared.receive(new) } else { Bag.shared.alter(id) { $0 = new } }
    if !isAgent, !Articles.shared.take(id, from: space) { isStuck = true }
    let kind = new.filed?.kind ?? ""
    if isNew {
      return Deed(
        project: project, item: id,
        words: kind == Filed.memo
          ? String(localized: .newsMemo(name, new.title))
          : String(
            localized: .newsItemNew(Projects.shared.project(project)?.name ?? "", Filed.title(kind))
          ),
        facts: new.filed?.facts ?? [], by: name, isGift: kind != Filed.memo, sign: .added)
    }
    if changed.contains(where: { $0.hasPrefix("like.") && fields[$0] != nil }) {
      return Deed(
        project: project, item: id, words: String(localized: .newsLiked(name, new.title)), by: name,
        sign: .like)
    }
    let told =
      Filed.names.filter { changed.contains("fact.\($0)") }
      + (isAgent ? [] : space.ownFacts(of: id, on: new)).filter { changed.contains("fact.\($0)") }
      .sorted()
    if told.count > 1 {
      return Deed(
        project: project, item: id,
        words: String(
          localized: .newsFactsChanged(
            name, new.title, told.map(Filed.title).formatted(.list(type: .and)))),
        facts: new.filed?.facts.filter { told.contains($0.name) } ?? [], by: name, sign: .added)
    }
    if let what = told.first {
      return Deed(
        project: project, item: id,
        words:
          new.filed?.text(what).map {
            String(localized: .newsFactChanged(name, new.title, Filed.title(what), $0))
          }
          ?? String(localized: .newsFactDeleted(name, new.title, Filed.title(what))),
        by: name, sign: .added)
    }
    if changed.contains("name"), let was = old?.title {
      return Deed(
        project: project, item: id, words: String(localized: .newsRenamed(name, was, new.title)),
        by: name,
        sign: .added)
    }
    if changed.contains("note"), let note = new.note {
      return Deed(
        project: project, item: id, words: String(localized: .newsNote(new.title, name)),
        note: note, by: name,
        sign: .added)
    }
    if !isAgent, let memo = space.memo(in: changed, on: id) {
      return Deed(
        project: project, item: id, words: String(localized: .newsNote(new.title, name)),
        note: memo, by: name, sign: .added)
    }
    if changed.contains("kind") {
      return Deed(
        project: project, item: id,
        words: String(localized: .newsKindChanged(name, new.title, Filed.title(kind))), by: name,
        sign: .added)
    }
    if changed.contains("link") || changed.contains("note") || changed.contains("summary")
      || changed.contains(where: { $0.hasPrefix("piece.") })
    {
      return Deed(
        project: project, item: id, words: String(localized: .newsCorrected(name, new.title)),
        by: name, sign: .added)
    }
    return nil
  }
}

// MARK: What of each thing is shared

/// One place in the keychain, for this iPhone only.
private enum Safe {
  private static let item: [CFString: Any] = [
    kSecClass: kSecClassGenericPassword, kSecAttrService: "com.marromugi.perula.together",
    kSecAttrAccount: "keys",
  ]
  #if DEBUG
    /// The builds UI tests run are not signed, and have no keychain. Their keys are made up, and lie with the test's files.
    private static var ofTests: URL? {
      ProcessInfo.processInfo.environment["PERULA_FILES"].map { _ in file("keys") }
    }
  #endif
  /// Nothing while the keychain can't be read; a fresh one when there is none.
  static func read<T: Codable>(_ type: T.Type) -> T? {
    #if DEBUG
      if let kept = ofTests {
        return try? JSONDecoder().decode(
          type, from: (try? Data(contentsOf: kept)) ?? Data(#"{"keys":{}}"#.utf8))
      }
    #endif
    var found: CFTypeRef?
    let status = SecItemCopyMatching(
      item.merging([kSecReturnData: true, kSecMatchLimit: kSecMatchLimitOne]) { $1 }
        as CFDictionary, &found)
    if status == errSecItemNotFound {
      return try? JSONDecoder().decode(type, from: Data(#"{"keys":{}}"#.utf8))
    }
    guard status == errSecSuccess, let data = found as? Data else { return nil }
    return try? JSONDecoder().decode(type, from: data)
  }
  static func save(_ value: some Encodable) -> Bool {
    guard let data = try? JSONEncoder().encode(value) else { return false }
    #if DEBUG
      if let kept = ofTests { return (try? data.write(to: kept)) != nil }
    #endif
    let new: [CFString: Any] = [
      kSecValueData: data, kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
    ]
    let status = SecItemUpdate(item as CFDictionary, new as CFDictionary)
    return status == errSecSuccess
      || status == errSecItemNotFound
        && SecItemAdd(item.merging(new) { $1 } as CFDictionary, nil) == errSecSuccess
  }
}
