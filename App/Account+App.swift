import Assistant
import Features
import Foundation

#if TESTFLIGHT
  import PhoneLog
#endif

extension Account {
  /// The build setting PERULA_SERVER_HOST names it.
  private static let server: String = {
    guard let server = Bundle.main.object(forInfoDictionaryKey: "PerulaServer") as? String else {
      preconditionFailure("Info.plist names no server")
    }
    return server
  }()

  /// The one of this app, which iOS may also start without a screen.
  static let shared = ofThisApp()

  private static func ofThisApp() -> Account {
    #if DEBUG
      // A UI test brings its own server, and a token when it starts signed in.
      let environment = ProcessInfo.processInfo.environment
      if let server = environment["PERULA_SERVER"] {
        return account(server, TokenInMemory(environment["PERULA_TOKEN"]))
      }
    #endif
    return account(server, Keychain())
  }

  /// What sharing goes over, once signed in.
  static func link() -> Link? {
    #if DEBUG
      let environment = ProcessInfo.processInfo.environment
      if let server = environment["PERULA_SERVER"] {
        return environment["PERULA_TOKEN"].map { Link(server: url(server), token: $0) }
      }
    #endif
    return Keychain().read().map { Link(server: url(server), token: $0) }
  }

  private static func account(_ server: String, _ tokens: any TokenStore) -> Account {
    #if TESTFLIGHT
      Account(
        server: url(server), tokens: tokens,
        calendar: WatchedCalendar(
          AllowedCalendar(PhoneCalendar(hidden: Calendars.shared.currentHiddenIDs)), log: log),
        watching: { WatchedTransport($0, log: log) })
    #else
      Account(
        server: url(server), tokens: tokens,
        calendar: AllowedCalendar(PhoneCalendar(hidden: Calendars.shared.currentHiddenIDs)))
    #endif
  }

  private static func url(_ text: String) -> URL {
    guard let url = URL(string: text) else { preconditionFailure("\(text) is not a URL") }
    return url
  }
}

#if DEBUG
  private final class TokenInMemory: TokenStore {
    private var token: String?
    init(_ token: String?) { self.token = token }
    func read() -> String? { token }
    func save(_ token: String) { self.token = token }
    func clear() { token = nil }
  }
#endif
