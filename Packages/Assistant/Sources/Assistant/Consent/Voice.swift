import ServerAPI

/// How the companion sounds. It changes nothing of what is done or true.
public nonisolated enum TalkVoice: Sendable, Equatable {
  case usual, polite, brief, lively
  /// As the person wrote it.
  case own(String)

  var sent: Components.Schemas.Voice {
    switch self {
    case .usual: .ours(.init(from: .ours, name: .usual))
    case .polite: .ours(.init(from: .ours, name: .polite))
    case .brief: .ours(.init(from: .ours, name: .brief))
    case .lively: .ours(.init(from: .ours, name: .lively))
    case .own(let words): .person(.init(from: .person, words: words.cut(toUTF16: VoiceChoice.most)))
    }
  }
}

/// What the person picked, and what they wrote, which stays while another is picked.
public nonisolated struct VoiceChoice: Sendable, Equatable {
  public enum Way: String, Sendable, CaseIterable { case usual, polite, brief, lively, own }
  /// The most the server takes.
  public static let most = 200

  public var way: Way
  public var words: String { didSet { words = words.cut(toUTF16: Self.most) } }
  public init(way: Way = .polite, words: String = "") {
    (self.way, self.words) = (way, words.cut(toUTF16: Self.most))
  }

  public var written: String { words.sent(toUTF16: Self.most) ?? "" }
  public var voice: TalkVoice {
    switch way {
    case .usual: .usual
    case .polite: .polite
    case .brief: .brief
    case .lively: .lively
    // Until something is written, it talks as it does before anything is picked.
    case .own: written.isEmpty ? Self().voice : .own(written)
    }
  }
}
