import Foundation

/// Where a page is, as the person knows it.
public nonisolated struct Site: Hashable, Sendable {
  /// The same with and without what only says which of its servers answers.
  public let name: String

  public init?(_ link: URL) {
    guard ["http", "https"].contains(link.scheme?.lowercased()),
      let host = link.host()?.lowercased()
    else { return nil }
    let name = String(host.replacing(/^(www|m)\./, with: ""))
    guard !name.isEmpty else { return nil }
    self.name = name
  }

  public var initial: String { name.prefix(1).uppercased() }
  public var isInstagram: Bool { name == "instagram.com" || name.hasSuffix(".instagram.com") }
  /// What its icon is kept as. A name from outside never leads to another folder.
  public var file: String {
    let plain = CharacterSet(
      charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789-.")
    return (name.addingPercentEncoding(withAllowedCharacters: plain) ?? "") + ".icon"
  }

  /// Whether a page that led on to the other is still at the same site. A short address leads to many.
  public func isSame(as other: Site) -> Bool {
    name == other.name || name.hasSuffix("." + other.name) || other.name.hasSuffix("." + name)
  }

  /// Whether an icon is fine enough to be told apart in the mark.
  public static func isFine(width: Int, height: Int) -> Bool { min(width, height) >= 32 }
  /// Whether anything of an icon is left on the white of the mark, by its pixels there as red, green, blue and one more.
  public static func isSeen(onWhite pixels: [UInt8]) -> Bool {
    let all = pixels.count / 4
    let seen = (0..<all).count { pixels[($0 * 4)..<($0 * 4 + 3)].contains { $0 < 200 } }
    return seen > 0 && seen * 50 >= all
  }
}
