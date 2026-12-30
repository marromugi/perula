/// The words of a field while the person speaks into it.
nonisolated public struct Spoken: Equatable, Sendable {
  /// A phrase as it is made out. Until it is settled, the next one takes its place.
  public struct Phrase: Equatable, Sendable {
    public let words: String
    public let isSettled: Bool
    public init(_ words: String, isSettled: Bool) {
      (self.words, self.isSettled) = (words, isSettled)
    }
  }
  private var settled: String
  private var passing = ""

  /// `before` is what the field holds already.
  public init(after before: String) { settled = before }

  public var words: String { Self.join(settled, passing) }

  public mutating func hear(_ phrase: Phrase) {
    if phrase.isSettled {
      (settled, passing) = (Self.join(settled, phrase.words), "")
    } else {
      passing = phrase.words
    }
  }

  /// Japanese runs on, and other words need a space between them.
  private static func join(_ first: String, _ next: String) -> String {
    guard let last = first.last, let start = next.first,
      !last.isWhitespace, !start.isWhitespace, !start.isPunctuation,
      !runsOn(last), !runsOn(start)
    else { return first + next }
    return "\(first) \(next)"
  }
  private static func runsOn(_ character: Character) -> Bool {
    character.unicodeScalars.contains {
      switch $0.value {
      case 0x2E80...0x9FFF, 0xF900...0xFAFF, 0xFF00...0xFFEF, 0x20000...0x3FFFF: true
      default: false
      }
    }
  }
}
