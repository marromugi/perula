import Foundation

/// Where on a card a value is. A field that holds several has a key for each, so that two people who add to it at the
/// same time both keep what they added.
public struct Slot: Hashable, Sendable {
  public var field: String
  /// Whose value it is, which one of a list it is, or the note the card is shown in. Empty in a field that holds one.
  public var key: String

  public init(_ field: String, _ key: String = "") { (self.field, self.key) = (field, key) }

  /// The names are written down and told to others, so they stay as they are.
  public static let name = Slot("name")
  public static let kind = Slot("kind")
  /// The one card it is in.
  public static let home = Slot("home")
  /// The card it turned out to be the same as.
  public static let same = Slot("same")
  /// Another card it is shown in as well. The value is its place in the order there.
  public static func shown(in note: Card.ID) -> Slot { Slot("shown", note) }

  init(written: String) {
    let parts = written.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)
    self.init(String(parts[0]), parts.count == 2 ? String(parts[1]) : "")
  }
  var written: String { key.isEmpty ? field : "\(field)#\(key)" }
}
