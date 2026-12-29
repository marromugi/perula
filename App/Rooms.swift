import Assistant
import Foundation
import Kept
import Together

/// The conversations with others. The words are sealed on the iPhones of those who are in them.
@Observable final class Rooms {
  struct Opened: Identifiable { let id: KeptRoom.ID }
  static let shared = Rooms()
  private(set) var all: [KeptRoom] = []
  var opened: Opened?
  /// What the agent has said so far, where it was called.
  private(set) var answering: [KeptRoom.ID: String] = [:]
  /// Why nothing came of it.
  private(set) var refusals: [KeptRoom.ID: String] = [:]
  /// Called where the person was not asked yet what may go to Claude.
  private(set) var waiting: (room: KeptRoom.ID, words: String)?
  @ObservationIgnored private var isLoaded = false
  @ObservationIgnored private var isRunning = false
  @ObservationIgnored private var isAgain = false
  private var sharing: Sharing { .shared }

  private init() { load() }
  private func load() {
    guard !isLoaded, isOpen("rooms") else { return }
    all = (stored("rooms") as RoomsFile?)?.rooms ?? []
    isLoaded = true
  }
  private func store() { if isLoaded { save(RoomsFile(rooms: all), "rooms") } }
  private func alter(_ id: KeptRoom.ID, _ change: (inout KeptRoom) -> Void) {
    guard let index = all.firstIndex(where: { $0.id == id }) else { return }
    change(&all[index])
    store()
  }

  // MARK: What the screens ask

  func room(_ id: KeptRoom.ID) -> KeptRoom? { all.first { $0.id == id } }
  /// The last one spoken in first.
  var shown: [KeptRoom] { all.filter { $0.state != .leaving }.sorted { $0.at > $1.at } }
  func title(_ room: KeptRoom) -> String {
    if !room.title.isEmpty { return room.title }
    let names = room.others + room.expected
    let asked = (room.asking + room.known).compactMap { sharing.companion($0)?.name }
    let all = names + asked.filter { !names.contains($0) }
    return all.isEmpty
      ? room.host ?? String(localized: .roomTitle) : all.formatted(.list(type: .and))
  }
  /// The one line of the first screen, and where it leads.
  var line: (words: String, room: KeptRoom.ID)? {
    for room in shown {
      if room.state == .invited, room.read == 0 {
        return (String(localized: .roomInvited(room.host ?? "")), room.id)
      }
      if let fresh = room.fresh { return (String(localized: .roomFresh(fresh.word.name)), room.id) }
    }
    return nil
  }
  func look(at id: KeptRoom.ID) {
    guard let room = room(id), room.state == .here, room.read != room.seen else { return }
    alter(id) { $0.read = $0.seen }
  }

  // MARK: Who is in it

  /// Begins a conversation. `earlier` is what was said with the agent alone, when the others may read it.
  func begin(
    with people: [Companion.ID], title: String, earlier: [(said: String, answer: String)]?
  ) -> KeptRoom.ID? {
    load()
    var room = KeptRoom(
      hosting: people, title: title, showsEarlier: earlier != nil, name: sharing.myName)
    guard isLoaded, sharing.keep(SealingKey(), ofRoom: room.id) else { return nil }
    for (said, answer) in earlier ?? [] {
      room.say(.init(name: sharing.myName, words: String(said.prefix(Self.longest))))
      room.say(
        .init(
          name: sharing.myName, words: String(answer.prefix(Self.longest)),
          agent: Agent.shared.name.words))
    }
    all.append(room)
    store()
    Task { await sync() }
    return room.id
  }
  func ask(_ people: [Companion.ID], into id: KeptRoom.ID) {
    alter(id) {
      $0.showsEarlier = false; $0.asking += people
    }
    Task { await sync() }
  }
  func take(_ invite: RoomInvite, from companion: Companion) {
    load()
    guard isLoaded, !all.contains(where: { $0.id == invite.room }),
      sharing.keep(invite.key, ofRoom: invite.room)
    else { return }
    all.append(KeptRoom(invite, from: companion))
    store()
  }
  func come(_ id: KeptRoom.ID) {
    alter(id) { ($0.state, $0.read) = (.coming, 0) }
    Task { await sync() }
  }
  /// The invitation stays, and is no longer told of by itself.
  func putOff(_ id: KeptRoom.ID) { alter(id) { $0.read = 1 } }
  func leave(_ id: KeptRoom.ID) {
    alter(id) { $0.state = .leaving }
    Task { await sync() }
  }

  // MARK: Talking

  static let longest = 4000
  func say(_ words: String, in id: KeptRoom.ID) {
    let words = String(words.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Self.longest))
    guard !words.isEmpty else { return }
    refusals[id] = nil
    alter(id) { $0.say(.init(name: sharing.myName, words: words)) }
    Task { await sync() }
    if Agent.shared.name.isCalled(in: words) { call(words, in: id) }
  }
  var unasked: [Sending.Kind] {
    waiting == nil ? [] : Sending.shared.permits.unasked(ofTalk: false)
  }
  func allowed() {
    guard let waiting, unasked.isEmpty else { return }
    self.waiting = nil
    call(waiting.words, in: waiting.room)
  }
  /// The agent of whoever calls it answers, from their iPhone, and is told only of what everyone there can see.
  private func call(_ words: String, in id: KeptRoom.ID) {
    guard answering[id] == nil, let room = room(id) else { return }
    waiting = (id, words)
    guard unasked.isEmpty else { return }
    waiting = nil
    let permits = Sending.shared.permits, name = Agent.shared.name.words, me = sharing.myName
    guard permits.allows(Permits.ofTalk(isReceipt: false)) else {
      refusals[id] = String(localized: .chatOff); return
    }
    guard let reader = Bag.shared.reader() else {
      refusals[id] = String(localized: .chatNeedsSignIn); return
    }
    let desk = RoomDesk(permits, among: room.company ?? [])
    // The last is what was just asked.
    let heard = room.messages.dropLast().suffix(40).compactMap { said in
      said.word.words.map { words in
        let who = said.word.agent.map { said.isMine ? nil : "\(said.word.name)の\($0)" }
        return Question.Company.Heard(who: who ?? said.word.name, words: words)
      }
    }
    answering[id] = ""
    Task {
      var answer = ""
      do throws(SharedRefusal) {
        guard let overview = await desk.overview() else { throw .failed }
        let question = Question(
          said: words, about: Telling.unseenAmongOthers, overview: overview,
          voice: Speaking.shared.choice.voice, name: name,
          company: .init(me: me, others: room.others, heard: heard))
        try await reader.answer(question, with: desk) {
          answer += $0
          answering[id] = answer
        }
        if answer.isEmpty { throw .failed }
        alter(id) {
          $0.say(.init(name: me, words: String(answer.prefix(Self.longest)), agent: name))
        }
      } catch {
        refusals[id] =
          switch error {
          case .signedOut: String(localized: .chatNeedsSignIn)
          case .dailyLimit: String(localized: .chatUsedUp)
          case .failed: String(localized: .chatFailed)
          }
      }
      answering[id] = nil
      await sync()
    }
  }

  // MARK: Keeping the same

  /// Sends what waits here, and takes in what came.
  func sync() async {
    load()
    guard isLoaded, let link = sharing.link() else { return }
    // What was written while it ran goes in another round.
    guard !isRunning else { isAgain = true; return }
    isRunning = true
    defer { isRunning = false }
    repeat {
      isAgain = false
      for id in all.map(\.id) {
        do throws(Link.Failure) { try await even(id, link) } catch {
          if case .offline = error { return }
        }
      }
    } while isAgain
  }
  private func even(_ id: KeptRoom.ID, _ link: Link) async throws(Link.Failure) {
    guard let room = room(id), let key = sharing.key(ofRoom: id) else { return }
    switch room.state {
    case .invited, .over: return
    case .leaving:
      if room.isMade {
        do { try await link.call("DELETE", "rooms/\(id)/me") } catch .refused(404) {}
      }
      all.removeAll { $0.id == id }
      store()
      sharing.forget(keyOfRoom: id)
      return
    case .coming:
      do { try await link.call("PUT", "rooms/\(id)/me") } catch .refused(404) {
        alter(id) { $0.state = .over }
        return
      }
      alter(id) {
        guard $0.state == .coming else { return }
        $0.state = .here
        $0.say(.init(name: sharing.myName))
      }
    case .here:
      if !room.isMade {
        try await link.call("PUT", "rooms/\(id)")
        alter(id) { $0.isMade = true }
      }
    }
    for companion in room.asking { try await invite(companion, to: id, key, link) }
    try await send(id, key, link)
    try await read(id, key, link)
  }
  private func invite(
    _ companion: Companion.ID, to id: KeptRoom.ID, _ key: SealingKey, _ link: Link
  ) async throws(Link.Failure) {
    guard let room = room(id) else { return }
    do {
      try await link.call(
        "PUT", "rooms/\(id)/guests/\(companion)", ["seesAll": room.showsEarlier])
      sharing.leave(
        RoomInvite(room: id, key: key, title: room.title, names: room.names), for: companion)
      alter(id) {
        $0.asking.removeAll { $0 == companion }
        if !$0.known.contains(companion) { $0.known.append(companion) }
      }
    } catch .refused(let status) where [403, 404, 409, 410].contains(status) {
      alter(id) { $0.asking.removeAll { $0 == companion } }
      refusals[id] = String(localized: .roomNotInvited(sharing.companion(companion)?.name ?? ""))
    }
  }
  private static let most = 800_000
  private func send(_ id: KeptRoom.ID, _ key: SealingKey, _ link: Link) async throws(Link.Failure) {
    while let posts = room(id)?.outbox.prefix(50), !posts.isEmpty {
      var size = 0, batch: [[String: String]] = [], done: Set<String> = []
      for post in posts {
        if let sealed = try? key.seal(post.word, at: "room \(id)") {
          size += sealed.utf8.count
          if size > Self.most, !batch.isEmpty { break }
          batch.append(["id": post.id, "sealed": sealed])
        }
        done.insert(post.id)
      }
      do {
        if !batch.isEmpty { try await link.call("POST", "rooms/\(id)/entries", ["entries": batch]) }
      } catch .refused(409) {
        refusals[id] = String(localized: .roomFull)
        return
      }
      alter(id) { $0.outbox.removeAll { done.contains($0.id) } }
    }
  }
  private func read(_ id: KeptRoom.ID, _ key: SealingKey, _ link: Link) async throws(Link.Failure) {
    do {
      while let seen = room(id)?.seen {
        let read = try await link.read("rooms/\(id)/entries?after=\(seen)", as: Link.Room.self)
        let came = read.entries.map { entry in
          KeptRoom.Came(
            seq: entry.seq, id: entry.id, by: entry.by, at: Self.moment(entry.at),
            word: try? key.open(entry.sealed, at: "room \(id)", as: RoomWord.self))
        }
        // Nothing is drawn or written again while nothing came.
        if let room = room(id), !came.isEmpty || room.members != read.people {
          alter(id) { $0.take(came, members: read.people) }
        }
        if opened?.id == id { look(at: id) }
        if !read.hasMore { return }
      }
    } catch .refused(404) { alter(id) { $0.state = .over } }
  }
  private static func moment(_ words: String) -> Date {
    (try? Date(words, strategy: .iso8601.time(includingFractionalSeconds: true)))
      ?? (try? Date(words, strategy: .iso8601)) ?? .now
  }
}
