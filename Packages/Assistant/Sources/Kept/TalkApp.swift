import Foundation

/// An AI service whose own app the person can go on talking in, and how a message is begun there.
public enum TalkApp: String, CaseIterable, Identifiable, Sendable {
  case claude

  public var id: Self { self }

  /// What the service calls itself when it comes in as an agent.
  public var name: String {
    switch self {
    case .claude: "Claude"
    }
  }

  /// Opens the app with `opening` written down and the next line free. It opens the service's page where there is no app.
  public func link(opening: String) -> URL? {
    switch self {
    case .claude: Self.link("https://claude.ai/new", ["q": opening + "\n"])
    }
  }

  private static func link(_ address: String, _ query: KeyValuePairs<String, String>) -> URL? {
    let pairs = query.map { "\($0)=\(escaped($1))" }.joined(separator: "&")
    return URL(string: "\(address)?\(pairs)")
  }
  /// `URLQueryItem` leaves a plus as it is, which a page reads as a space.
  private static func escaped(_ text: String) -> String {
    text.utf8.map { byte in
      let isPlain =
        UInt8(ascii: "a")...UInt8(ascii: "z") ~= byte
        || UInt8(ascii: "A")...UInt8(ascii: "Z") ~= byte
        || UInt8(ascii: "0")...UInt8(ascii: "9") ~= byte
      return isPlain ? String(UnicodeScalar(byte)) : String(format: "%%%02X", byte)
    }.joined()
  }
}

extension TogetherFile {
  /// The apps whose agent sees the thing, so that it can look it up and write back what it finds.
  public func talkApps(seeing item: UUID, in project: UUID) -> [TalkApp] {
    let agents = Set(
      spaces.filter {
        $0.project == project && !$0.isEnded && !$0.isSeen && !$0.hidden.contains(item)
      }.map(\.companion))
    let names = companions.filter { $0.agent != nil && !$0.isGone && agents.contains($0.id) }
      .map(\.name)
    return TalkApp.allCases.filter { names.contains($0.name) }
  }
}
