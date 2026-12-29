import Foundation

/// What the person calls their agent. It stands above the diary, and calls the agent in a conversation with others.
public struct AgentName: Equatable, Sendable {
  public static let usual = AgentName(known: "perula")
  public static let longest = 12
  public let words: String

  /// Nothing when it couldn't be called by it.
  public init?(_ written: String) {
    let words = written.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !words.isEmpty, words.count <= Self.longest, words.utf16.count <= 60,
      words.contains(where: { $0.isLetter || $0.isNumber }),
      !words.contains(where: { $0.isNewline || Self.marks.contains($0) })
    else { return nil }
    self.words = words
  }
  private init(known words: String) { self.words = words }
  private static let marks: Set<Character> = ["@", "＠"]

  /// Whether what was said calls it, as in 「@テルラ、どこがいい？」. Its name alone doesn't, since the others may only
  /// be talking about it.
  public func isCalled(in said: String) -> Bool {
    let plain = { (words: String) in
      words.folding(options: [.caseInsensitive, .widthInsensitive], locale: nil)
    }
    let said = plain(said), call = "@" + plain(words)
    let isLatin = { (one: Character?) in
      one.map { $0.isASCII && ($0.isLetter || $0.isNumber) } ?? false
    }
    var rest = said.startIndex..<said.endIndex
    while let found = said.range(of: call, range: rest) {
      let before =
        found.lowerBound > said.startIndex ? said[said.index(before: found.lowerBound)] : nil
      let after = found.upperBound < said.endIndex ? said[found.upperBound] : nil
      // Neither an address such as a@perula.example, nor another name that begins the same.
      if !isLatin(before), !(isLatin(call.last) && isLatin(after)) { return true }
      rest = found.upperBound..<said.endIndex
    }
    return false
  }
}
