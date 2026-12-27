import Foundation
import Observation
import ServerAPI

/// The conversation on screen, kept in step with the one on the server.
@Observable
public final class Talk {
  public private(set) var exchanges: [Exchange] = []
  /// False until the server's conversation has been asked for once, whether or not it could be read.
  public private(set) var isLoaded = false
  public private(set) var isDeleting = false

  private let server: Server
  private let calendar: any CalendarReader
  private let signedOut: (Talk) -> Void
  private let pause: (Duration) async throws -> Void
  private var following: [UUID: Task<Void, Never>] = [:]
  /// The messages the server is known to have, so that a break is no reason to send them again.
  private var arrived: Set<UUID> = []
  /// Failed questions that were asked again, which the server still has.
  private var replaced: Set<UUID> = []
  /// Counts what changed here, so that a conversation read meanwhile is known to be old.
  private var changes = 0

  var isFollowing: Bool { !following.isEmpty }

  /// The server takes no longer message, counted in UTF-16 units.
  private static let longestMessage = 2000
  private static let reconnections = 3

  init(
    server: Server, calendar: any CalendarReader,
    pause: @escaping (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
    signedOut: @escaping (Talk) -> Void
  ) {
    self.server = server
    self.calendar = calendar
    self.pause = pause
    self.signedOut = signedOut
  }

  public func canSend(_ text: String) -> Bool {
    let message = Self.message(text)
    return !isDeleting && !message.isEmpty && message.utf16.count <= Self.longestMessage
  }

  /// The text as it stood when an edit pressed the return key, which a field of several lines writes as a line break.
  /// Nil for any other edit. The last characters typed, or a word that was corrected, can come in the same edit.
  public static func returned(from old: String, to new: String) -> String? {
    let start = old.commonPrefix(with: new, options: .literal)
    let (removed, added) = (old.dropFirst(start.count), new.dropFirst(start.count))
    let end = zip(removed.reversed(), added.reversed()).prefix { $0 == $1 }.count
    let typed = added.dropLast(end)
    guard typed.last?.isNewline == true else { return nil }
    if typed.count == 1 { return old }
    let word = typed.dropLast()
    guard word.count <= longestWordWithReturn, !word.contains(where: \.isNewline) else {
      return nil
    }
    return start + word + added.suffix(end)
  }

  /// A longer edit that ends in a line break is taken for a paste.
  private static let longestWordWithReturn = 8

  public func send(_ text: String) {
    guard canSend(text) else { return }
    let exchange = Exchange(id: UUID(), question: Self.message(text), answer: .working(text: ""))
    exchanges.append(exchange)
    follow(exchange)
  }

  /// Sends again what got no answer. A question that failed goes, and is asked anew at the end.
  public func sendAgain(_ id: UUID) {
    guard !isDeleting, let index = exchanges.firstIndex(where: { $0.id == id }) else { return }
    switch exchanges[index].answer {
    case .unreached:
      exchanges[index].answer = .working(text: "")
      follow(exchanges[index])
    case .unanswered:
      guard let question = exchanges[index].question else { return }
      replaced.insert(id)
      exchanges.remove(at: index)
      send(question)
    case .working, .answered, .calendarDenied, .dailyLimit:
      break
    }
  }

  /// Reads the conversation, trying until it can, and takes up every answer that isn't finished.
  public func load() async {
    var wait = Duration.seconds(2)
    while !Task.isCancelled {
      do {
        if try await read() { return }
      } catch Refusal.signedOut {
        return signedOut(self)
      } catch {
        guard !Task.isCancelled else { return }
        isLoaded = true
        do { try await pause(wait) } catch { return }
        wait = min(wait * 2, .seconds(30))
      }
    }
  }

  /// Deletes every message and answer, here and on the server.
  public func deleteAll() async throws {
    guard !isDeleting else { return }
    isDeleting = true
    defer { isDeleting = false }
    changes += 1
    // A message still on its way could reach the server after the deletion.
    let tasks = Array(following.values)
    for task in tasks { task.cancel() }
    for task in tasks { await task.value }
    following = [:]
    do {
      try await server.deleteConversation()
      exchanges = []
      changes += 1
    } catch Refusal.signedOut {
      signedOut(self)
    } catch {
      for exchange in exchanges where exchange.isWorking { follow(exchange) }
      throw error
    }
  }

  /// False when something changed here while it was being read.
  private func read() async throws -> Bool {
    let before = changes
    let read = withoutFailedTries(try await server.conversation().compactMap(Exchange.init))
    guard before == changes, !isDeleting else { return false }
    arrived.formUnion(read.map(\.id))
    // The connection an answer came over can be dead without a word, as after a while in the background.
    for exchange in read where !exchange.isWorking {
      following.removeValue(forKey: exchange.id)?.cancel()
    }
    exchanges = merged(read)
    isLoaded = true
    for exchange in read where exchange.isWorking && following[exchange.id] == nil {
      follow(exchange, from: .follow)
    }
    return true
  }

  /// What was read, with what only this iPhone knows left where it stood.
  private func merged(_ read: [Exchange]) -> [Exchange] {
    let isRead = Set(read.map(\.id))
    var result = read.map { exchange in
      following[exchange.id] == nil
        ? exchange : exchanges.first { $0.id == exchange.id } ?? exchange
    }
    var before: UUID?
    for (index, exchange) in exchanges.enumerated() {
      defer { before = isRead.contains(exchange.id) || isOnlyHere(exchange) ? exchange.id : before }
      guard !isRead.contains(exchange.id), isOnlyHere(exchange) else { continue }
      let next = exchanges[(index + 1)...].first { isRead.contains($0.id) }
      let place =
        result.firstIndex { $0.id == before }.map { $0 + 1 }
        ?? result.firstIndex { $0.id == next?.id } ?? result.endIndex
      result.insert(exchange, at: place)
    }
    return result
  }

  private func isOnlyHere(_ exchange: Exchange) -> Bool {
    following[exchange.id] != nil || exchange.answer == .unreached
      || exchange.answer == .dailyLimit
  }

  private func follow(_ exchange: Exchange, from step: Step? = nil) {
    changes += 1
    let first = step ?? exchange.question.map(Step.send) ?? .follow
    following[exchange.id] = Task {
      await run(exchange.id, from: first)
      guard !Task.isCancelled else { return }
      following[exchange.id] = nil
      changes += 1
    }
  }

  private enum Step {
    case send(String)
    case follow
    case reply(requestID: String, Components.Schemas.PhoneReply)
  }

  /// Goes through an answer to its end: every step can be taken again, since the server does each only once.
  private func run(_ id: UUID, from first: Step) async {
    var step = first
    var breaks = 0
    while !Task.isCancelled {
      do {
        var last: Components.Schemas.Answer?
        try await take(step, for: id) { answer in
          guard !Task.isCancelled else { return }
          self.arrived.insert(id)
          last = answer
          self.show(.init(answer), for: id)
        }
        guard let last, last.state != .working else { throw Refusal.failed }
        guard last.state == .waitingForPhone, let request = last.phoneRequest else { return }
        let reading = await calendar.plans(from: request.from, to: request.to)
        step = .reply(requestID: request.id, .init(reading, for: request))
      } catch {
        if Task.isCancelled { return }
        switch error {
        case Refusal.signedOut:
          return signedOut(self)
        case Refusal.dailyLimit:
          return show(.dailyLimit, for: id)
        case Refusal.gone:
          return exchanges.removeAll { $0.id == id }
        default:
          breaks += 1
          guard arrived.contains(id), breaks <= Self.reconnections else {
            return show(.unreached, for: id)
          }
          do { try await pause(.seconds(1)) } catch { return }
        }
      }
    }
  }

  private func take(
    _ step: Step, for id: UUID, each: (Components.Schemas.Answer) -> Void
  ) async throws {
    switch step {
    case .send(let text): try await server.send(text, id: id, each: each)
    case .follow: try await server.followAnswer(to: id, each: each)
    case .reply(let requestID, let reply):
      try await server.reply(reply, to: requestID, of: id, each: each)
    }
  }

  private func show(_ answer: Exchange.Answer, for id: UUID) {
    guard let index = exchanges.firstIndex(where: { $0.id == id }) else { return }
    exchanges[index].answer = answer
  }

  /// The server keeps a question that failed also after it was asked again.
  private func withoutFailedTries(_ exchanges: [Exchange]) -> [Exchange] {
    exchanges.enumerated().filter { index, exchange in
      guard exchange.answer == .unanswered, let question = exchange.question else { return true }
      return !replaced.contains(exchange.id)
        && !exchanges[(index + 1)...].contains { $0.question == question }
    }.map(\.element)
  }

  private static func message(_ text: String) -> String {
    text.trimmingCharacters(in: .whitespacesAndNewlines)
  }
}
