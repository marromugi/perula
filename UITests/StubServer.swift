import Foundation
import Network
import Synchronization

/// The server's side of the conversation, on this simulator: it asks the phone for today and answers with what it got.
/// It runs on a queue of its own, since a test holds the main thread while it waits for the screen.
final class StubServer: Sendable {
  enum Mood { case answering, silent, usedUp }
  struct Event: Codable {
    let title: String
    let start: String
    let end: String
    let isAllDay: Bool
  }

  private struct State {
    var mood = Mood.answering
    var requests: [String] = []
    var bodies: [(path: String, body: Data)] = []
    var replies: [Data] = []
    var given: [String: (status: String, type: String, body: String)] = [:]
    /// What answers each request to a path in turn, from what was sent.
    var steps: [String: [@Sendable (Data) -> [String]]] = [:]
    var delay = 0.0
    var spaces: [String: Space] = [:]
    /// What each person left there, by "person/id".
    var shelves: [String: Data] = [:]
    var isFull = false, isFailing = false
    var rooms: [String: Room] = [:]
  }
  /// A conversation: those who may come in, and from which word on each reads.
  private struct Room {
    var people: [(name: String, state: String, after: Int?)]
    var words: [Space.Word] = []
  }
  /// What people leave for each other, as the server keeps it: sealed, and in the order it came.
  fileprivate struct Space {
    struct Word { let id: String, sealed: String, by: String }
    var people: Set<String>
    /// The only one who may write, where the others only see.
    var writer: String?
    var words: [Word] = []
    /// Who lent each picture.
    var pictures: [String: String] = [:]
    /// Who left. What was used together can still be read by the one who stayed.
    var left: Set<String> = []
    var isEnded: Bool { !left.isEmpty }
  }
  /// Lets two people know each other, as if they had met.
  func connect(_ space: String, _ people: Set<String>) {
    state.withLock { $0.spaces[space] = Space(people: people) }
  }
  /// The pictures that lie on the server, sealed, and to whom each goes.
  var pictures: [(sealed: Data, spaces: Set<String>)] {
    state.withLock { state in
      state.shelves.map { shelf, sealed in
        (
          sealed,
          Set(
            state.spaces.filter { space in
              space.value.pictures.contains { "\($0.value)/\($0.key)" == shelf }
            }.keys)
        )
      }
    }
  }
  /// Gives out no picture for now.
  var isFailing: Bool {
    get { state.withLock { $0.isFailing } }
    set { state.withLock { $0.isFailing = newValue } }
  }
  var isFull: Bool {
    get { state.withLock { $0.isFull } }
    set { state.withLock { $0.isFull = newValue } }
  }
  /// Everything that lies on the server, as it could be read there.
  var kept: [String] { state.withLock { $0.spaces.values.flatMap { $0.words.map(\.sealed) } } }
  /// How many words a person could fetch from spaces that are still open.
  func waiting(for person: String) -> Int {
    state.withLock {
      $0.spaces.values.filter { $0.people.contains(person) && !$0.isEnded }.reduce(0) {
        $0 + $1.words.filter { $0.by != person }.count
      }
    }
  }
  private let state = Mutex(State())
  private let queue = DispatchQueue(label: "stub-server")
  private let listener: NWListener

  init() throws { listener = try NWListener(using: .tcp, on: .any) }

  var mood: Mood {
    get { state.withLock { $0.mood } }
    set { state.withLock { $0.mood = newValue } }
  }
  var requests: [String] { state.withLock { $0.requests } }
  /// What was sent to a path, in order.
  func sent(to path: String) -> [Data] {
    state.withLock { $0.bodies.filter { $0.path == path }.map(\.body) }
  }
  /// Answers what is asked at a path with this from now on.
  func give(
    _ path: String, _ body: String, type: String = "application/json", status: String = "200 OK"
  ) {
    state.withLock { $0.given[path] = (status, type, body) }
  }
  /// How long what was given takes to come, in seconds.
  var delay: Double {
    get { state.withLock { $0.delay } }
    set { state.withLock { $0.delay = newValue } }
  }
  func give(_ path: String, events: [String]) {
    give(path, Self.stream(events), type: "text/event-stream")
  }
  /// Answers the next requests to a path one by one, each from what it was sent.
  func give(_ path: String, steps: [@Sendable (Data) -> [String]]) {
    state.withLock { $0.steps[path] = steps }
  }
  private static func stream(_ events: [String]) -> String {
    events.map { "data: \($0)\n\n" }.joined()
  }
  /// Every reply the phone sent about its calendar, as it was written.
  var replies: [Data] { state.withLock { $0.replies } }

  /// The address it can be reached at.
  func start() async -> String {
    listener.newConnectionHandler = { connection in
      connection.start(queue: self.queue)
      self.read(connection, Data())
    }
    await withCheckedContinuation { (ready: CheckedContinuation<Void, Never>) in
      listener.stateUpdateHandler = { state in
        if case .ready = state { ready.resume() }
      }
      listener.start(queue: queue)
    }
    return "http://127.0.0.1:\(listener.port?.rawValue ?? 0)"
  }

  func stop() { listener.cancel() }

  private func read(_ connection: NWConnection, _ before: Data) {
    connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 16) { data, _, isDone, _ in
      let all = before + (data ?? Data())
      if let request = Request(all) {
        self.answer(request, on: connection)
      } else if !isDone {
        self.read(connection, all)
      }
    }
  }

  private func answer(_ request: Request, on connection: NWConnection) {
    state.withLock {
      $0.requests.append("\(request.method) \(request.path)")
      $0.bodies.append((request.path, request.body))
    }
    let mood = mood
    if mood == .silent { return connection.cancel() }
    let step = state.withLock { state in
      state.steps[request.path].flatMap { $0.isEmpty ? nil : $0 }.map { steps in
        state.steps[request.path] = Array(steps.dropFirst())
        return steps[0]
      }
    }
    if let step {
      let told = Self.stream(step(request.body))
      queue.asyncAfter(deadline: .now() + delay) {
        self.send("200 OK", "text/event-stream", told, on: connection)
      }
      return
    }
    if let given = state.withLock({ $0.given[String(request.path.prefix { $0 != "?" })] }) {
      queue.asyncAfter(deadline: .now() + delay) {
        self.send(given.status, given.type, given.body, on: connection)
      }
      return
    }
    if request.path.contains("/pictures/") {
      let (status, body) = picture(request)
      return send(status, "application/octet-stream", body, on: connection)
    }
    if request.path.hasPrefix("/v1/spaces"), let (status, body) = share(request) {
      return send(status, body == nil ? nil : "application/json", body ?? "", on: connection)
    }
    if request.path.hasPrefix("/v1/rooms/") {
      let (status, body) = talk(request)
      return send(status, body == nil ? nil : "application/json", body ?? "", on: connection)
    }
    switch (request.method, request.path) {
    case ("GET", "/v1/conversation"):
      send("200 OK", "application/json", #"{"exchanges":[]}"#, on: connection)
    // Two iPhones that have nothing new for each other.
    case ("GET", let path) where path.hasPrefix("/v1/spaces/"):
      send(
        "200 OK", "application/json", #"{"entries":[],"hasMore":false,"isEnded":false}"#,
        on: connection)
    case ("POST", let path) where path.hasPrefix("/v1/spaces"):
      send("204 No Content", nil, "", on: connection)
    case ("DELETE", "/v1/conversation"):
      send("204 No Content", nil, "", on: connection)
    case ("POST", "/v1/messages") where mood == .usedUp:
      send("429 Too Many Requests", "application/json", #"{"code":"dailyLimit"}"#, on: connection)
    case ("POST", "/v1/messages"):
      let today = Calendar.current.startOfDay(for: .now)
      let span =
        #""from":"\#(today.ISO8601Format())","to":"\#((today + 86400).ISO8601Format())""#
      let asking =
        #"{"state":"waitingForPhone","text":"","events":[],"phoneRequest":{"id":"1",\#(span)}}"#
      send("200 OK", "text/event-stream", "data: \(asking)\n\n", on: connection)
    case ("POST", let path) where path.hasSuffix("/phone-requests/1/reply"):
      state.withLock { $0.replies.append(request.body) }
      let answer = Self.answer(to: request.body)
      // Long enough to see the phone say what it is doing.
      queue.asyncAfter(deadline: .now() + 2) {
        self.send("200 OK", "text/event-stream", "data: \(answer)\n\n", on: connection)
      }
    default:
      send("404 Not Found", "application/json", #"{"code":"notFound"}"#, on: connection)
    }
  }

  /// Each lies there once, for as long as some space shows it.
  private func picture(_ request: Request) -> (String, Data) {
    let parts = request.path.split(separator: "/").map(String.init), id = parts.last ?? ""
    let shelf = "\(request.person)/\(id)", none = Data(#"{"code":"notFound"}"#.utf8)
    return state.withLock { state in
      if parts.count == 3 {
        if state.isFull { return ("409 Conflict", Data(#"{"code":"full"}"#.utf8)) }
        state.shelves[shelf] = request.body
        return ("204 No Content", Data())
      }
      guard var space = state.spaces[parts[2]], space.people.contains(request.person),
        !space.left.contains(request.person), !space.isEnded || space.writer == nil
      else { return ("404 Not Found", none) }
      if request.method == "GET" {
        if state.isFailing { return ("500 Internal Server Error", Data()) }
        let found = space.pictures[id].flatMap { state.shelves["\($0)/\(id)"] }
        return found.map { ("200 OK", $0) } ?? ("404 Not Found", none)
      }
      if space.isEnded { return ("410 Gone", Data(#"{"code":"ended"}"#.utf8)) }
      guard space.writer.map({ $0 == request.person }) ?? true else {
        return ("403 Forbidden", Data(#"{"code":"viewOnly"}"#.utf8))
      }
      if request.method == "PUT" {
        guard state.shelves[shelf] != nil else {
          return ("409 Conflict", Data(#"{"code":"noPicture"}"#.utf8))
        }
        space.pictures[id] = request.person
      } else {
        space.pictures[id] = nil
      }
      state.spaces[parts[2]] = space
      Self.clear(&state)
      return ("204 No Content", Data())
    }
  }
  private static func clear(_ state: inout State) {
    let lent = Set(state.spaces.values.flatMap { $0.pictures.map { "\($0.value)/\($0.key)" } })
    state.shelves = state.shelves.filter { lent.contains($0.key) }
  }

  private func talk(_ request: Request) -> (String, String?) {
    struct Guest: Decodable { let seesAll: Bool }
    struct Words: Decodable {
      struct Word: Decodable { let id: String, sealed: String }
      let entries: [Word]
    }
    let parts = request.path.prefix { $0 != "?" }.split(separator: "/").map(String.init)
    let after = Int(request.path.split(separator: "=").last ?? "") ?? 0, me = request.person
    let none = ("404 Not Found", #"{"code":"notFound"}"#), done = ("204 No Content", nil as String?)
    return state.withLock { state in
      if request.method == "PUT", parts.count == 3 {
        if state.rooms[parts[2]] == nil { state.rooms[parts[2]] = Room(people: [(me, "here", 0)]) }
        return done
      }
      guard var room = state.rooms[parts[2]],
        let index = room.people.firstIndex(where: { $0.name == me && $0.state != "left" })
      else { return none }
      switch (request.method, parts[3]) {
      case ("PUT", "guests"):
        guard let guest = state.spaces[parts[4]]?.people.first(where: { $0 != me }) else {
          return none
        }
        let sees = (try? JSONDecoder().decode(Guest.self, from: request.body))?.seesAll == true
        room.people.append((guest, "invited", sees ? 0 : nil))
      case ("PUT", _):
        room.people[index].state = "here"
        room.people[index].after = room.people[index].after ?? room.words.count
      case ("DELETE", _): room.people[index].state = "left"
      case ("POST", _):
        for word in (try? JSONDecoder().decode(Words.self, from: request.body))?.entries ?? []
        where !room.words.contains(where: { $0.id == word.id }) {
          room.words.append(.init(id: word.id, sealed: word.sealed, by: me))
        }
      default:
        guard room.people[index].state == "here" else { return none }
        let from = max(after, room.people[index].after ?? 0), at = Date.now.ISO8601Format()
        let words = room.words.enumerated().dropFirst(from).map { place, word in
          let by = room.people.firstIndex { $0.name == word.by } ?? -1
          return
            #"{"seq":\#(place + 1),"id":"\#(word.id)","by":\#(by),"at":"\#(at)","sealed":"\#(word.sealed)"}"#
        }
        let people = room.people.map { #"{"state":"\#($0.state)","isMe":\#($0.name == me)}"# }
        return (
          "200 OK",
          #"{"people":[\#(people.joined(separator: ","))],"entries":[\#(words.joined(separator: ","))],"hasMore":false}"#
        )
      }
      state.rooms[parts[2]] = room
      return done
    }
  }

  /// Nothing for a space the tests did not speak of.
  private func share(_ request: Request) -> (String, String?)? {
    struct New: Decodable { let id: String, like: String, isViewing: Bool? }
    struct Words: Decodable {
      struct Word: Decodable { let id: String, sealed: String }
      let entries: [Word]
    }
    let parts = request.path.prefix { $0 != "?" }.split(separator: "/").map(String.init)
    let after = Int(request.path.split(separator: "=").last ?? "") ?? 0
    return state.withLock { state in
      if request.method == "POST", parts.count == 2 {
        guard let new = try? JSONDecoder().decode(New.self, from: request.body),
          let like = state.spaces[new.like]
        else { return nil }
        if state.spaces[new.id] == nil {
          state.spaces[new.id] = Space(
            people: like.people, writer: new.isViewing == true ? request.person : nil)
        }
        return ("204 No Content", nil)
      }
      guard parts.count > 2, var space = state.spaces[parts[2]] else { return nil }
      guard space.people.contains(request.person), !space.left.contains(request.person),
        !space.isEnded || space.writer == nil
      else {
        return ("404 Not Found", #"{"code":"notFound"}"#)
      }
      switch request.method {
      case "DELETE":
        space.left.insert(request.person)
        if space.writer != nil || space.left == space.people {
          space.pictures = [:]
          state.spaces[parts[2]] = space
          Self.clear(&state)
        }
      case "POST":
        if space.isEnded { return ("410 Gone", #"{"code":"ended"}"#) }
        guard space.writer.map({ $0 == request.person }) ?? true else {
          return ("403 Forbidden", #"{"code":"viewOnly"}"#)
        }
        for word in (try? JSONDecoder().decode(Words.self, from: request.body))?.entries ?? []
        where !space.words.contains(where: { $0.id == word.id }) {
          space.words.append(.init(id: word.id, sealed: word.sealed, by: request.person))
        }
      default:
        let words = space.words.enumerated().dropFirst(after).map { index, word in
          #"{"seq":\#(index + 1),"id":"\#(word.id)","sealed":"\#(word.sealed)","isMine":\#(word.by == request.person)}"#
        }
        return (
          "200 OK",
          #"{"entries":[\#(words.joined(separator: ","))],"hasMore":false,"isEnded":\#(space.isEnded)}"#
        )
      }
      state.spaces[parts[2]] = space
      return ("204 No Content", nil)
    }
  }

  private struct Reply: Decodable {
    let access: String
    let events: [Event]
  }
  private struct Answer: Encodable {
    let state: String
    let text: String
    let events: [Event]
  }

  private static func answer(to body: Data) -> String {
    guard let reply = try? JSONDecoder().decode(Reply.self, from: body) else { return "" }
    let titles = reply.events.map(\.title).joined(separator: ", ")
    let answer =
      reply.access == "granted"
      ? Answer(state: "answered", text: "Today: \(titles).", events: reply.events)
      : Answer(state: "calendarDenied", text: "", events: [])
    return (try? JSONEncoder().encode(answer)).map { String(decoding: $0, as: UTF8.self) } ?? ""
  }

  private func send(_ status: String, _ type: String?, _ body: String, on connection: NWConnection)
  { send(status, type, Data(body.utf8), on: connection) }
  private func send(_ status: String, _ type: String?, _ body: Data, on connection: NWConnection) {
    let kind = type.map { "Content-Type: \($0)\r\n" } ?? ""
    let head =
      "HTTP/1.1 \(status)\r\n\(kind)Content-Length: \(body.count)\r\nConnection: close\r\n\r\n"
    connection.send(
      content: Data(head.utf8) + body, isComplete: true,
      completion: .contentProcessed { _ in connection.cancel() })
  }
}

private struct Request {
  let method: String
  let path: String
  /// Whose iPhone it came from.
  let person: String
  let body: Data

  /// Nil until all of it has arrived.
  init?(_ data: Data) {
    guard let end = data.firstRange(of: Data("\r\n\r\n".utf8)) else { return nil }
    let lines = String(decoding: data[..<end.lowerBound], as: UTF8.self).components(
      separatedBy: "\r\n")
    let first = lines[0].components(separatedBy: " ")
    let length = lines.compactMap { line -> Int? in
      let parts = line.lowercased().components(separatedBy: ": ")
      return parts[0] == "content-length" ? Int(parts[1]) : nil
    }.first
    let body = data[end.upperBound...]
    if let length {
      guard body.count >= length else { return nil }
    } else if lines.contains(where: { $0.lowercased() == "transfer-encoding: chunked" }) {
      guard data.suffix(5) == Data("0\r\n\r\n".utf8) else { return nil }
    }
    method = first[0]
    path = first[1]
    person =
      lines.first { $0.lowercased().hasPrefix("authorization: bearer ") }.map {
        String($0.dropFirst(22))
      } ?? ""
    self.body = Data(body)
  }
}
