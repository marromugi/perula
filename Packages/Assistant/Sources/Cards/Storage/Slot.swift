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

  /// Someone who sees a card, and what is in it.
  public static func person(_ who: String) -> Slot { Slot("people", who) }
  /// Whom alone it is for, wherever it is.
  public static let onlyFor = Slot("onlyFor")
  /// What decides who sees a card.
  var isAboutSight: Bool { self == .home || self == .onlyFor || field == "people" }

  /// How the value of a slot is known.
  public static func source(of slot: Slot) -> Slot { Slot("source", slot.written) }

  public init(written: String) {
    let parts = written.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)
    let field = String(parts[0]).replacing("%23", with: "#").replacing("%25", with: "%")
    self.init(field, parts.count == 2 ? String(parts[1]) : "")
  }
  var written: String {
    let field = field.replacing("%", with: "%25").replacing("#", with: "%23")
    return key.isEmpty ? field : "\(field)#\(key)"
  }
}
