import Foundation
import HTTPTypes
import OpenAPIRuntime
import ServerAPI

/// Why the server didn't do what it was asked.
enum Refusal: Error {
  case signedOut
  /// The message is no longer in the conversation.
  case gone
  case dailyLimit
  case failed
}

/// The one place that talks to the server.
struct Server {
  private let client: Client
  private let url: URL
  private let token: String?

  init(url: URL, transport: any ClientTransport, token: String?) {
    (self.url, self.token) = (url, token)
    client = Client(
      serverURL: url, configuration: .init(dateTranscoder: Moments()), transport: transport,
      middlewares: token.map { [Bearer(token: $0)] } ?? [])
  }

  /// The same server, reached another way.
  func over(_ transport: any ClientTransport) -> Server {
    Server(url: url, transport: transport, token: token)
  }
  /// What says who is asking.
  var authorization: String? { token.map(Bearer.header) }

  func signIn(identityToken: String, nonce: String) async throws -> String {
    let output = try await client.signIn(
      body: .json(.init(identityToken: identityToken, nonce: nonce)))
    switch output {
    case .ok(let ok): return try ok.body.json.token
    case .unauthorized: throw Refusal.signedOut
    case .badRequest, .contentTooLarge, .internalServerError, .undocumented: throw Refusal.failed
    }
  }

  func send(_ text: String, id: UUID, each: (Components.Schemas.Answer) -> Void) async throws {
    let message = Components.Schemas.MessageInput(
      id: id.uuidString.lowercased(), text: text, timeZone: TimeZone.current.identifier)
    switch try await client.sendMessage(body: .json(message)) {
    case .ok(let ok): try await read(ok.body.textEventStream, each)
    case .unauthorized: throw Refusal.signedOut
    case .notFound: throw Refusal.gone
    case .tooManyRequests: throw Refusal.dailyLimit
    case .badRequest, .contentTooLarge, .internalServerError, .undocumented: throw Refusal.failed
    }
  }

  func followAnswer(to id: UUID, each: (Components.Schemas.Answer) -> Void) async throws {
    switch try await client.followAnswer(path: .init(messageId: id.uuidString.lowercased())) {
    case .ok(let ok): try await read(ok.body.textEventStream, each)
    case .unauthorized: throw Refusal.signedOut
    case .notFound: throw Refusal.gone
    case .badRequest, .contentTooLarge, .internalServerError, .undocumented: throw Refusal.failed
    }
  }

  func reply(
    _ reply: Components.Schemas.PhoneReply, to requestID: String, of id: UUID,
    each: (Components.Schemas.Answer) -> Void
  ) async throws {
    let output = try await client.replyToPhoneRequest(
      path: .init(messageId: id.uuidString.lowercased(), requestId: requestID), body: .json(reply))
    switch output {
    case .ok(let ok): try await read(ok.body.textEventStream, each)
    case .unauthorized: throw Refusal.signedOut
    case .notFound: throw Refusal.gone
    case .badRequest, .contentTooLarge, .internalServerError, .undocumented: throw Refusal.failed
    }
  }

  func conversation() async throws -> [Components.Schemas.Exchange] {
    switch try await client.readConversation() {
    case .ok(let ok): return try ok.body.json.exchanges
    case .unauthorized: throw Refusal.signedOut
    case .contentTooLarge, .internalServerError, .undocumented: throw Refusal.failed
    }
  }

  func readShared(_ input: Components.Schemas.SharedInput) async throws
    -> Components.Schemas.SharedReading
  {
    switch try await client.readShared(body: .json(input)) {
    case .ok(let ok): return try ok.body.json
    case .unauthorized: throw Refusal.signedOut
    case .tooManyRequests: throw Refusal.dailyLimit
    case .badRequest, .contentTooLarge, .internalServerError, .undocumented: throw Refusal.failed
    }
  }

  func readForNotebook(_ input: Components.Schemas.NotebookInput) async throws
    -> Components.Schemas.NotebookReading
  {
    switch try await client.readForNotebook(body: .json(input)) {
    case .ok(let ok): return try ok.body.json
    case .unauthorized: throw Refusal.signedOut
    case .tooManyRequests: throw Refusal.dailyLimit
    case .badRequest, .contentTooLarge, .internalServerError, .undocumented: throw Refusal.failed
    }
  }

  func writeDay(_ input: Components.Schemas.DayInput) async throws -> Components.Schemas.DayArticle
  {
    switch try await client.writeDay(body: .json(input)) {
    case .ok(let ok): return try ok.body.json
    case .unauthorized: throw Refusal.signedOut
    case .tooManyRequests: throw Refusal.dailyLimit
    case .badRequest, .contentTooLarge, .internalServerError, .undocumented: throw Refusal.failed
    }
  }

  func writeQuietDay(_ input: Components.Schemas.QuietDayInput) async throws
    -> Components.Schemas.FoundArticle
  {
    switch try await client.writeQuietDay(body: .json(input)) {
    case .ok(let ok): return try ok.body.json
    case .unauthorized: throw Refusal.signedOut
    case .tooManyRequests: throw Refusal.dailyLimit
    case .badRequest, .contentTooLarge, .internalServerError, .undocumented: throw Refusal.failed
    }
  }

  func choosePocketLooks(_ input: Components.Schemas.PocketLooksInput) async throws
    -> Components.Schemas.PocketLooks
  {
    switch try await client.choosePocketLooks(body: .json(input)) {
    case .ok(let ok): return try ok.body.json
    case .unauthorized: throw Refusal.signedOut
    case .tooManyRequests: throw Refusal.dailyLimit
    case .badRequest, .contentTooLarge, .internalServerError, .undocumented: throw Refusal.failed
    }
  }

  func makeTool(_ input: Components.Schemas.ToolInput) async throws -> Components.Schemas.Tool {
    switch try await client.makeTool(body: .json(input)) {
    case .ok(let ok): return try ok.body.json
    case .unauthorized: throw Refusal.signedOut
    case .tooManyRequests: throw Refusal.dailyLimit
    case .badRequest, .contentTooLarge, .internalServerError, .undocumented: throw Refusal.failed
    }
  }

  func talk(_ input: Components.Schemas.TalkInput, each: (Components.Schemas.Told) -> Void)
    async throws
  {
    switch try await client.talk(body: .json(input)) {
    case .ok(let ok):
      for try await event in try ok.body.textEventStream.asDecodedServerSentEventsWithJSONData(
        of: Components.Schemas.Told.self)
      {
        if let told = event.data { each(told) }
      }
    case .unauthorized: throw Refusal.signedOut
    case .tooManyRequests: throw Refusal.dailyLimit
    case .badRequest, .contentTooLarge, .internalServerError, .undocumented: throw Refusal.failed
    }
  }

  /// One step of an answer to what was asked about the cards.
  func turn(_ input: Components.Schemas.TurnInput, each: (Components.Schemas.Turned) -> Void)
    async throws
  {
    switch try await client.takeTurn(body: .json(input)) {
    case .ok(let ok):
      for try await event in try ok.body.textEventStream.asDecodedServerSentEventsWithJSONData(
        of: Components.Schemas.Turned.self)
      {
        if let turned = event.data { each(turned) }
      }
    case .unauthorized: throw Refusal.signedOut
    case .tooManyRequests: throw Refusal.dailyLimit
    case .badRequest, .contentTooLarge, .internalServerError, .undocumented: throw Refusal.failed
    }
  }

  func deleteConversation() async throws {
    switch try await client.deleteConversation() {
    case .noContent: return
    case .unauthorized: throw Refusal.signedOut
    case .contentTooLarge, .internalServerError, .undocumented: throw Refusal.failed
    }
  }

  private func read(_ body: HTTPBody, _ each: (Components.Schemas.Answer) -> Void) async throws {
    let events = body.asDecodedServerSentEventsWithJSONData(
      of: Components.Schemas.Answer.self, decoder: Moments.decoder)
    for try await event in events {
      if let answer = event.data { each(answer) }
    }
  }
}

private nonisolated struct Bearer: ClientMiddleware {
  let token: String
  static func header(_ token: String) -> String { "Bearer \(token)" }

  @concurrent func intercept(
    _ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String,
    next:
      @concurrent @Sendable (HTTPRequest, HTTPBody?, URL) async throws -> (HTTPResponse, HTTPBody?)
  ) async throws -> (HTTPResponse, HTTPBody?) {
    var request = request
    request.headerFields[.authorization] = Self.header(token)
    return try await next(request, body, baseURL)
  }
}
