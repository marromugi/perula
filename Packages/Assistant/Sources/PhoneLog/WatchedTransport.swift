import Assistant
import Foundation
import HTTPTypes
import OpenAPIRuntime
import ServerAPI
import Synchronization

/// Carries requests to the server and puts what went over in the log: no header but the kind of a response,
/// and nothing of a sign-in, since those hold tokens.
public final class WatchedTransport: ClientTransport {
  private let transport: any ClientTransport
  private let log: PhoneLog
  private let unfinished = Unfinished()

  public init(_ transport: any ClientTransport, log: PhoneLog) {
    self.transport = transport
    self.log = log
  }

  @concurrent public func send(
    _ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String
  ) async throws -> (HTTPResponse, HTTPBody?) {
    let talk = log.talk
    var body = body
    var message = Self.message(in: request.path)
    var question: String?
    if operationID == Operations.SendMessage.id, let sent = body {
      let data = try await Data(collecting: sent, upTo: Self.largestBody)
      body = HTTPBody(data)
      let input = try JSONDecoder().decode(Components.Schemas.MessageInput.self, from: data)
      message = UUID(uuidString: input.id)
      question = input.text
    }
    let task = message?.uuidString ?? operationID
    let isRetry = unfinished.holds(task)
    if let question { log.add(.asked(text: question), message: message, in: talk) }
    log.add(.requestStarted(operation: operationID, isRetry: isRetry), message: message)

    let watched = WatchedRequest(
      operation: operationID, task: task, message: message, talk: talk, log: log,
      unfinished: unfinished)
    // Before it, since the server can have deleted everything without its reply arriving, and after it, since the
    // conversation can have been read meanwhile.
    let isDeletion = operationID == Operations.DeleteConversation.id
    if isDeletion {
      unfinished.note(task, isFinished: false)
      log.forgetConversation()
    }
    defer { if isDeletion { log.forgetConversation() } }
    let response: HTTPResponse
    let responseBody: HTTPBody?
    do {
      (response, responseBody) = try await transport.send(
        request, body: body, baseURL: baseURL, operationID: operationID)
    } catch {
      watched.end(isStop(error) ? .stopped : .unreached(LoggedError(error)))
      throw error
    }
    if isDeletion, response.status == .noContent { log.add(.conversationDeleted) }
    guard response.status == .ok, let responseBody, let kind = watched.kindRead else {
      watched.end(.status(response.status.code))
      return (response, responseBody)
    }
    let contentType = response.headerFields[.contentType]
    if let contentType, !contentType.lowercased().hasPrefix(kind) {
      watched.end(.unreadable(LoggedError(contentType: contentType)))
      return (response, responseBody)
    }
    return (
      response,
      HTTPBody(
        WatchedBody(body: responseBody, request: watched), length: responseBody.length,
        iterationBehavior: .single)
    )
  }

  private static let largestBody = 1 << 20

  /// The message in a path such as `/v1/messages/<id>/answer`.
  private static func message(in path: String?) -> UUID? {
    let parts = (path ?? "").split(separator: "/")
    guard let place = parts.firstIndex(of: "messages") else { return nil }
    return parts.dropFirst(place + 1).first.flatMap { UUID(uuidString: String($0)) }
  }
}

/// What the last request for it did not finish, so that the next one is another try: a message by its id, and the rest
/// by the name of the operation.
private final class Unfinished: Sendable {
  private let tasks = Mutex<Set<String>>([])

  func holds(_ task: String) -> Bool { tasks.withLock { $0.contains(task) } }

  func note(_ task: String, isFinished: Bool) {
    tasks.withLock { tasks in
      if isFinished { tasks.remove(task) } else { tasks.insert(task) }
    }
  }
}

/// A request that has begun, and what is put in the log once it is over.
private struct WatchedRequest: Sendable {
  let operation: String
  let task: String
  let message: UUID?
  let talk: PhoneLog.Talk
  let log: PhoneLog
  let unfinished: Unfinished
  let clock = Stopwatch()

  /// The kind of response that is put in the log, or nil where only its status is.
  var kindRead: String? {
    switch operation {
    case Operations.SendMessage.id, Operations.FollowAnswer.id, Operations.ReplyToPhoneRequest.id:
      "text/event-stream"
    case Operations.ReadConversation.id: "application/json"
    default: nil
    }
  }

  func end(_ end: Event.RequestEnd, _ bytes: Data = Data()) {
    var end = end
    var isFinished = false
    do {
      if operation == Operations.ReadConversation.id {
        if end == .status(200) {
          try addConversation(bytes)
          isFinished = true
        }
      } else if message == nil {
        isFinished = end == .status(200) || end == .status(204)
      } else {
        let answer = try Self.lastAnswer(in: bytes)
        if let answer { log.add(.answer(.init(answer)), message: message, in: talk) }
        isFinished = answer.map { $0.state != .working } ?? false
        if end == .status(200), !isFinished { end = .unfinished }
      }
    } catch {
      end = .unreadable(LoggedError(error))
    }
    unfinished.note(task, isFinished: isFinished)
    log.add(
      .requestEnded(operation: operation, end: end, seconds: clock.seconds), message: message)
  }

  private func addConversation(_ bytes: Data) throws {
    let read = try Moments.decoder.decode(Components.Schemas.Conversation.self, from: bytes)
    // Until a deletion is known to be done, what is read can be gone from the server a moment later.
    let deletion = Operations.DeleteConversation.id
    if read.exchanges.isEmpty { unfinished.note(deletion, isFinished: true) }
    let isLeaving = unfinished.holds(deletion)
    let newest = isLeaving ? nil : read.exchanges.last
    log.add(
      .conversationRead(
        count: read.exchanges.count, newestQuestion: newest?.text,
        newestAnswer: newest.map { .init($0.answer) }),
      message: newest.flatMap { UUID(uuidString: $0.id) }, in: talk)
  }

  /// Each event of a stream holds the whole answer so far, so the last whole event is enough.
  private static func lastAnswer(in bytes: Data) throws -> Components.Schemas.Answer? {
    let events = String(decoding: bytes, as: UTF8.self).components(separatedBy: "\n\n").dropLast()
    guard let last = events.last else { return nil }
    let data = last.hasPrefix("data: ") ? last.dropFirst("data: ".count) : last[...]
    return try Moments.decoder.decode(Components.Schemas.Answer.self, from: Data(data.utf8))
  }
}

extension Event.Answer {
  fileprivate init(_ answer: Components.Schemas.Answer) {
    self.init(
      state: answer.state.rawValue, text: answer.text,
      plans: answer.events.map { LoggedPlan(Plan($0)) })
  }
}

/// The bytes of a response as they are, told of once they end, break, or are no longer listened to.
private struct WatchedBody: AsyncSequence, Sendable {
  let body: HTTPBody
  let request: WatchedRequest

  func makeAsyncIterator() -> Iterator {
    Iterator(bytes: body.makeAsyncIterator(), request: request)
  }

  final class Iterator: AsyncIteratorProtocol {
    private var bytes: HTTPBody.Iterator
    private let request: WatchedRequest
    private var read = Data()
    private var isOver = false

    init(bytes: HTTPBody.Iterator, request: WatchedRequest) {
      self.bytes = bytes
      self.request = request
    }

    deinit { end(.stopped) }

    @concurrent func next() async throws -> HTTPBody.ByteChunk? {
      do {
        let chunk = try await bytes.next()
        if let chunk { read.append(contentsOf: chunk) } else { end(.status(200)) }
        return chunk
      } catch {
        end(isStop(error) ? .stopped : .broken(LoggedError(error)))
        throw error
      }
    }

    private func end(_ end: Event.RequestEnd) {
      guard !isOver else { return }
      isOver = true
      request.end(end, read)
    }
  }
}

private func isStop(_ error: any Error) -> Bool {
  error is CancellationError || (error as? URLError)?.code == .cancelled
}
