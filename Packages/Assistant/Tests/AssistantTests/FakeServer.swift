import Foundation
import HTTPTypes
import OpenAPIRuntime

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

@testable import Assistant

/// Answers each request with what the test lined up for that operation, and keeps what it was sent.
actor FakeServer: ClientTransport {
  struct Request: Sendable {
    let operation: String
    let path: String
    let authorization: String?
    let body: String
  }

  enum Response: Sendable {
    case json(Int, String)
    case events([String])
    /// The events, and then the connection breaks.
    case brokenEvents([String])
    case unreachable
    /// Waits until the test calls `open()`, or the request is cancelled.
    indirect case held(Response)
  }

  private(set) var requests: [Request] = []
  private var lined: [String: [Response]] = [:]
  private var fallback: [String: Response] = [:]
  private var gate: [CheckedContinuation<Void, Never>] = []
  private var isOpen = false

  init(_ lined: [String: [Response]] = [:]) { self.lined = lined }

  /// What an operation answers once nothing is lined up for it, instead of being unreachable.
  func always(_ operation: String, _ response: Response) {
    fallback[operation] = response
  }

  func line(_ operation: String, _ responses: Response...) {
    lined[operation, default: []] += responses
  }

  func open() {
    isOpen = true
    for waiting in gate { waiting.resume() }
    gate = []
  }

  func operations() -> [String] { requests.map(\.operation) }

  func send(
    _ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String
  ) async throws -> (HTTPResponse, HTTPBody?) {
    let text = if let body { try await String(collecting: body, upTo: 1 << 20) } else { "" }
    requests.append(
      .init(
        operation: operationID, path: request.path ?? "",
        authorization: request.headerFields[.authorization], body: text))
    guard var responses = lined[operationID], !responses.isEmpty else {
      if let response = fallback[operationID] { return try await deliver(response) }
      throw URLError(.notConnectedToInternet)
    }
    let response = responses.removeFirst()
    lined[operationID] = responses
    return try await deliver(response)
  }

  private func deliver(_ response: Response) async throws -> (HTTPResponse, HTTPBody?) {
    switch response {
    case .unreachable: throw URLError(.notConnectedToInternet)
    case .json(let status, let body):
      return (
        HTTPResponse(
          status: .init(code: status), headerFields: [.contentType: "application/json"]),
        HTTPBody(body)
      )
    case .events(let events): return Self.stream(events, breaks: false)
    case .brokenEvents(let events): return Self.stream(events, breaks: true)
    case .held(let response):
      if !isOpen { await withCheckedContinuation { gate.append($0) } }
      try Task.checkCancellation()
      return try await deliver(response)
    }
  }

  private static func stream(_ events: [String], breaks: Bool) -> (HTTPResponse, HTTPBody?) {
    let chunks = AsyncThrowingStream<ArraySlice<UInt8>, any Error> { continuation in
      for event in events { continuation.yield(ArraySlice("data: \(event)\n\n".utf8)) }
      continuation.finish(throwing: breaks ? URLError(.networkConnectionLost) : nil)
    }
    return (
      HTTPResponse(status: .ok, headerFields: [.contentType: "text/event-stream"]),
      HTTPBody(chunks, length: .unknown)
    )
  }
}

enum Said {
  static let dentist =
    #"{"title":"歯医者","start":"2026-12-22T15:00:00+09:00","end":"2026-12-22T15:30:00+09:00","isAllDay":false}"#
  static let working = #"{"state":"working","text":"","events":[]}"#
  static let half = #"{"state":"working","text":"15時に","events":[]}"#
  static let answered = #"{"state":"answered","text":"15時に歯医者です。","events":[\#(dentist)]}"#
  static let denied = #"{"state":"calendarDenied","text":"","events":[]}"#
  static let unanswered = #"{"state":"unanswered","text":"","events":[]}"#
  static let waiting = waiting(for: "7")

  static func waiting(for id: String) -> String {
    #"{"state":"waitingForPhone","text":"","events":[],"phoneRequest":{"id":"\#(id)","from":"2026-12-22T00:00:00+09:00","to":"2026-12-23T00:00:00+09:00"}}"#
  }

  static func problem(_ code: String) -> String { #"{"code":"\#(code)"}"# }

  static func conversation(_ exchanges: (id: UUID, text: String, answer: String)...) -> String {
    let written = exchanges.map {
      #"{"id":"\#($0.id.uuidString.lowercased())","author":"person","text":"\#($0.text)","sentAt":"2026-12-22T05:00:00.123Z","answer":\#($0.answer)}"#
    }
    return #"{"exchanges":[\#(written.joined(separator: ","))]}"#
  }
}

final class FakeCalendar: CalendarReader {
  var reading: CalendarReading
  private(set) var asked: [ClosedRange<Date>] = []

  init(_ reading: CalendarReading = .plans([])) { self.reading = reading }

  func plans(from: Date, to: Date) async -> CalendarReading {
    asked.append(from...to)
    return reading
  }
}

final class FakeTokens: TokenStore {
  struct Full: Error {}
  var token: String?
  var isFull = false

  init(_ token: String? = nil) { self.token = token }

  func read() -> String? { token }
  func save(_ token: String) throws {
    if isFull { throw Full() }
    self.token = token
  }
  func clear() { token = nil }
}

let address = URL(filePath: "/")

/// Waits for something that other tasks bring about.
func until(_ what: String, _ isMet: () async -> Bool) async throws {
  for _ in 0..<2000 {
    if await isMet() { return }
    try await Task.sleep(for: .milliseconds(1))
  }
  throw Waited(what: what)
}

struct Waited: Error { let what: String }
