import Foundation
import Observation
import OpenAPIRuntime
import OpenAPIURLSession

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

/// Keeps the word that the person signed in, on this iPhone only.
public protocol TokenStore {
  func read() -> String?
  func save(_ token: String) throws
  func clear()
}

/// Whether the person has agreed to their words and plans being sent. The screen that says what is sent is the only
/// way to sign in, and only an account that is signed in has a talk, so nothing is sent before it.
@Observable
public final class Account {
  public private(set) var talk: Talk?
  public private(set) var reader: SharedReader?

  private let tokens: any TokenStore
  private let calendar: any CalendarReader
  private let connect: (String?) -> Server

  /// `watching` is given what carries the requests, and gives back what carries them instead.
  public convenience init(
    server: URL, tokens: any TokenStore, calendar: any CalendarReader,
    watching: (any ClientTransport) -> any ClientTransport = { $0 }
  ) {
    let session = URLSessionConfiguration.ephemeral
    session.timeoutIntervalForRequest = 60
    let transport = URLSessionTransport(
      configuration: .init(session: URLSession(configuration: session)))
    self.init(server: server, transport: watching(transport), tokens: tokens, calendar: calendar)
  }

  package init(
    server: URL, transport: any ClientTransport, tokens: any TokenStore,
    calendar: any CalendarReader
  ) {
    self.tokens = tokens
    self.calendar = calendar
    connect = { Server(url: server, transport: transport, token: $0) }
    if let token = tokens.read() { start(token) }
  }

  /// Trades Apple's word for one of the server's own. `nonce` is the value whose SHA-256 Apple was given.
  public func signIn(identityToken: String, nonce: String) async throws {
    let token = try await connect(nil).signIn(identityToken: identityToken, nonce: nonce)
    try tokens.save(token)
    start(token)
  }

  private func start(_ token: String) {
    reader = SharedReader(server: connect(token)) { [weak self] in
      guard let self, tokens.read() == token else { return }
      tokens.clear()
      talk = nil
      reader = nil
    }
    talk = Talk(server: connect(token), calendar: calendar) { [weak self] refused in
      // Word can still come for a sign-in that has since been replaced.
      guard let self, talk === refused else { return }
      tokens.clear()
      talk = nil
      reader = nil
    }
  }
}
