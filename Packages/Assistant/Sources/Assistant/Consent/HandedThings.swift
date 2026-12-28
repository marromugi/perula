import Foundation
import HTTPTypes
import OpenAPIRuntime
import ServerAPI

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

public nonisolated enum FieldType: String, Codable, CaseIterable, Sendable {
  case text, number, money, moment, place, person
}

/// What a notebook keeps, without anything that is written in it.
public nonisolated struct NotebookShape: Equatable, Sendable {
  public struct Field: Equatable, Sendable {
    public var name: String
    public var type: FieldType
    public init(name: String, type: FieldType) { (self.name, self.type) = (name, type) }
  }
  public var name: String
  public var isMoney: Bool
  public var fields: [Field]
  public init(name: String, isMoney: Bool, fields: [Field]) {
    (self.name, self.isMoney, self.fields) = (name, isMoney, fields)
  }
}

/// What leaves the iPhone when the person asks with a picture or for a notebook.
public struct HandedThing: Sendable {
  /// As much of the request as the server takes, in UTF-16 units.
  package static let mostOfRequest = 1000
  public var request: String?
  public var wordsInPicture: String?
  /// A JPEG of at most 360,000 bytes.
  public var picture: Data?
  public var notebooks: [NotebookShape]
  public var declined: [String]
  public init(
    request: String?, wordsInPicture: String?, picture: Data?, notebooks: [NotebookShape],
    declined: [String]
  ) {
    (self.request, self.wordsInPicture, self.picture) = (request, wordsInPicture, picture)
    (self.notebooks, self.declined) = (notebooks, declined)
  }
}

public enum HandedReading: Sendable {
  public enum Source: String, Codable, Sendable { case written, said, guessed }
  public struct Value: Sendable {
    public var field: String
    public var value: String
    public var source: Source
    public init(field: String, value: String, source: Source) {
      (self.field, self.value, self.source) = (field, value, source)
    }
  }
  /// A line of a receipt. The lines may not add up to the total.
  public struct Item: Sendable {
    public var name: String
    /// Like 1280 JPY.
    public var amount: String
  }
  case write(NotebookShape, [Value], [Item])
  case propose(NotebookShape, [Value], [Item])
  case open(NotebookShape)
  case answer(String)
  /// Without words when the iPhone is to ask in its own.
  case ask(String?)
}

extension SharedReader {
  public func read(_ thing: HandedThing) async throws(SharedRefusal) -> HandedReading {
    do {
      return try await Self.reading { try await server.readForNotebook(thing.sent) }
    } catch {
      if error == .signedOut { onSignedOut() }
      throw error
    }
  }

  /// What `read` would send, for iOS to carry while the app is closed.
  public func letter(_ thing: HandedThing) async throws -> (request: URLRequest, body: Data) {
    let desk = Desk()
    _ = try? await server.over(desk).readForNotebook(thing.sent)
    guard let written = await desk.written else { throw SharedRefusal.failed }
    return written
  }

  /// Reads what came back for a letter, maybe in an app started anew.
  public static func reading(status: Int, type: String?, body: Data) async throws(SharedRefusal)
    -> HandedReading
  {
    let reply = Reply(status: status, type: type, body: body)
    return try await reading {
      try await Server(url: URL(filePath: "/"), transport: reply, token: nil).readForNotebook(
        .init(timeZone: "", language: .en, notebooks: [], declined: []))
    }
  }

  /// The server no longer takes the sign-in the letter went out with, which may have been replaced since.
  public func refused(_ letter: URLRequest?) {
    let sent = letter?.value(forHTTPHeaderField: "Authorization")
    if sent == nil || sent == server.authorization { onSignedOut() }
  }

  private static func reading(
    _ ask: () async throws -> Components.Schemas.NotebookReading
  ) async throws(SharedRefusal) -> HandedReading {
    do {
      guard let reading = HandedReading(try await ask()) else { throw Refusal.failed }
      return reading
    } catch Refusal.signedOut {
      throw .signedOut
    } catch Refusal.dailyLimit {
      throw .dailyLimit
    } catch {
      throw .failed
    }
  }
}

/// Keeps the request that is given to it and sends nothing.
private actor Desk: ClientTransport {
  struct Kept: Error {}
  private(set) var written: (request: URLRequest, body: Data)?

  func send(_ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String) async throws
    -> (HTTPResponse, HTTPBody?)
  {
    guard let body, let path = request.path,
      let url = URL(string: baseURL.absoluteString.trimmingSuffix("/") + path)
    else { throw Kept() }
    var letter = URLRequest(url: url)
    letter.httpMethod = request.method.rawValue
    for field in request.headerFields {
      letter.setValue(field.value, forHTTPHeaderField: field.name.canonicalName)
    }
    written = (letter, try await Data(collecting: body, upTo: 1 << 22))
    throw Kept()
  }
}

/// Answers with what has already come.
private struct Reply: ClientTransport {
  let status: Int
  let type: String?
  let body: Data

  func send(_ request: HTTPRequest, body _: HTTPBody?, baseURL: URL, operationID: String)
    async throws -> (HTTPResponse, HTTPBody?)
  {
    var response = HTTPResponse(status: .init(code: status))
    response.headerFields[.contentType] = type
    return (response, HTTPBody(body))
  }
}

extension String {
  fileprivate nonisolated func trimmingSuffix(_ suffix: String) -> String {
    hasSuffix(suffix) ? String(dropLast(suffix.count)) : self
  }
}

extension HandedThing {
  fileprivate var sent: Components.Schemas.NotebookInput {
    .init(
      timeZone: TimeZone.current.identifier,
      language: Locale.current.language.languageCode == .japanese ? .ja : .en,
      request: request?.cut(toUTF16: Self.mostOfRequest),
      wordsInPicture: wordsInPicture?.cut(toUTF16: 10_000),
      picture: picture?.base64EncodedString(),
      notebooks: notebooks.compactMap(\.sent).prefix(50).map(\.self),
      declined: Array(declined.suffix(50)))
  }
}

extension NotebookShape {
  /// Nothing where it has no name or no fields, since the server would refuse the others with it.
  fileprivate var sent: Components.Schemas.Notebook? {
    let fields = fields.compactMap { field in
      field.name.sent(toUTF16: 60).map {
        Components.Schemas.NotebookField(
          name: $0, _type: .init(rawValue: field.type.rawValue) ?? .text)
      }
    }
    guard let name = name.sent(toUTF16: 60), !fields.isEmpty else { return nil }
    return .init(
      name: name, template: isMoney ? .money : nil, fields: Array(fields.prefix(20)))
  }
  fileprivate init(_ notebook: Components.Schemas.Notebook) {
    self.init(
      name: notebook.name, isMoney: notebook.template == .money,
      fields: notebook.fields.map {
        .init(name: $0.name, type: .init(rawValue: $0._type.rawValue) ?? .text)
      })
  }
}

extension HandedReading {
  fileprivate init?(_ reading: Components.Schemas.NotebookReading) {
    let notebook = reading.notebook.map(NotebookShape.init)
    let values = reading.values.map {
      Value(
        field: $0.field, value: $0.value, source: .init(rawValue: $0.source.rawValue) ?? .guessed)
    }
    let items = (reading.items ?? []).map { Item(name: $0.name, amount: $0.amount) }
    switch (reading.does, notebook, reading.words) {
    case (.write, let notebook?, _): self = .write(notebook, values, items)
    case (.propose, let notebook?, _): self = .propose(notebook, values, items)
    case (.open, let notebook?, _): self = .open(notebook)
    case (.answer, _, let words?): self = .answer(words)
    case (.ask, _, let words): self = .ask(words)
    default: return nil
    }
  }
}
