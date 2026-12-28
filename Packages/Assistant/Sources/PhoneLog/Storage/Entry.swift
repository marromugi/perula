import Foundation

/// One thing that happened, as it is kept in the file. Cases and their labels are the stored format: add, don't rename.
public struct Entry: Codable, Identifiable, Equatable, Sendable {
  public let id: UUID
  public let at: Date
  public let build: String
  /// The message it was about, as the server's log names it.
  public let message: UUID?
  public let event: Event
}

public enum Event: Codable, Equatable, Sendable {
  /// What the person sent.
  case asked(text: String)
  case calendarRead(from: Date, to: Date, found: Found, seconds: Double)
  /// The last the server said of an answer before its stream ended, which can be half of it.
  case answer(Answer)
  /// The conversation as the server has it, with its newest exchange unless it is being deleted.
  case conversationRead(count: Int, newestQuestion: String?, newestAnswer: Answer?)
  case conversationDeleted
  case requestStarted(operation: String, isRetry: Bool)
  case requestEnded(operation: String, end: RequestEnd, seconds: Double)
  case signIn(SignIn)
  /// The files were compared with the book made of them. `differences` counts them by the file and the field, and holds
  /// nothing of what is kept.
  case bookCompared(cards: Int, differences: [String: Int], seconds: Double)
  case bookFailed(LoggedError)

  public enum Found: Codable, Equatable, Sendable {
    case denied
    case plans([LoggedPlan])
  }

  public struct Answer: Codable, Equatable, Sendable {
    /// As the server names it, such as `answered`.
    public let state: String
    public let text: String
    public let plans: [LoggedPlan]
  }

  public enum RequestEnd: Codable, Equatable, Sendable {
    case status(Int)
    /// No response came.
    case unreached(LoggedError)
    /// The connection was lost in the middle of the response.
    case broken(LoggedError)
    /// A response came, and it was not what the app knows how to read.
    case unreadable(LoggedError)
    /// The response ended before the answer did.
    case unfinished
    /// The app stopped listening.
    case stopped
  }

  public enum SignIn: Codable, Equatable, Sendable {
    case done
    case canceled
    case failed(LoggedError)
  }

  /// Whether it holds what was said or planned, which goes when the person deletes their conversations.
  var holdsConversation: Bool {
    switch self {
    case .asked, .calendarRead, .answer, .conversationRead: true
    case .conversationDeleted, .requestStarted, .requestEnded, .signIn, .bookCompared, .bookFailed:
      false
    }
  }
}

public struct LoggedPlan: Codable, Equatable, Sendable {
  public let title: String
  public let start: Date
  public let end: Date
  public let isAllDay: Bool
}

/// An error by its kind. Its words are kept only for the kinds whose words hold nothing of what was sent: others, such as
/// the generated client's, write out the whole request with its token.
public struct LoggedError: Codable, Equatable, Sendable {
  public let domain: String
  public let code: Int
  public let words: String?

  public init(_ error: any Error) {
    words =
      switch error {
      case let error as URLError: error.localizedDescription
      case let error as DecodingError: Self.place(of: error)
      default: nil
      }
    let error = error as NSError
    domain = error.domain
    code = error.code
  }

  /// A response of a kind the app doesn't read.
  init(contentType: String) {
    domain = "Content-Type"
    code = 0
    words = contentType
  }

  /// What was wrong and at which key, without the value that stood there.
  private static func place(of error: DecodingError) -> String {
    let (kind, path): (String, [any CodingKey]) =
      switch error {
      case .typeMismatch(_, let context): ("typeMismatch", context.codingPath)
      case .valueNotFound(_, let context): ("valueNotFound", context.codingPath)
      case .keyNotFound(let key, let context): ("keyNotFound", context.codingPath + [key])
      case .dataCorrupted(let context): ("dataCorrupted", context.codingPath)
      @unknown default: ("unknown", [])
      }
    return "\(kind) \(path.map(\.stringValue).joined(separator: "."))"
  }
}
