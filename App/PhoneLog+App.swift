#if TESTFLIGHT
  import Assistant
  import AuthenticationServices
  import Foundation
  import OSLog
  import PhoneLog

  extension Account {
    static let log: PhoneLog = {
      let logger = Logger(subsystem: "com.marromugi.perula", category: "log")
      let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
      return PhoneLog(folder: folder, build: build ?? "?") { error in
        logger.error("could not be kept: \(error, privacy: .private)")
      }
    }()

    private static var folder: URL {
      #if DEBUG
        // A UI test starts with nothing logged.
        if ProcessInfo.processInfo.environment["PERULA_SERVER"] != nil {
          return .temporaryDirectory.appending(path: "log-\(UUID())")
        }
      #endif
      return .applicationSupportDirectory.appending(path: "log")
    }
  }

  extension PhoneLog {
    func signInEnded(_ result: Result<Void, any Error>) {
      switch result {
      case .success: signInEnded(.done)
      case .failure(let error) where (error as? ASAuthorizationError)?.code == .canceled:
        signInEnded(.canceled)
      case .failure(let error): signInEnded(.failed(LoggedError(error)))
      }
    }
  }
#endif
