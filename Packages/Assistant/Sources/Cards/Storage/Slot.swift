import Foundation
import Together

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

  /// Says that it is a pocket. Only pockets have anything in them.
  public static let pocket = Slot("pocket")
  /// The card that says which day a pocket is about.
  public static let date = Slot("date")
  /// The template a card is filled in by.
  public static let template = Slot("template")
  /// Its place among the others in its pocket.
  public static let order = Slot("order")

  /// Someone who sees a card, and what is in it.
  public static func person(_ who: String) -> Slot { Slot("people", who) }
  /// Whom alone it is for, wherever it is.
  public static let onlyFor = Slot("onlyFor")
  /// What decides who sees a card.
  var isAboutSight: Bool { self == .home || self == .onlyFor || field == "people" }

  /// How the value of a slot is known.
  public static func source(of slot: Slot) -> Slot { Slot("source", slot.written) }

  public init(written: String) {
    // Nearly all are written as they are, and there are a hundred thousand of them.
    if !written.utf8.contains(where: { $0 == UInt8(ascii: "#") || $0 == UInt8(ascii: "%") }) {
      self.init(written)
      return
    }
    let (field, key) = written.cut(at: "#")
    self.init(
      field == Self.goneAsAField
        ? Replica.gone
        : !field.utf8.contains(UInt8(ascii: "%"))
          ? field
          : field.replacingOccurrences(of: "%23", with: "#", options: .literal)
            .replacingOccurrences(of: "%25", with: "%", options: .literal),
      key ?? "")
  }
  var written: String {
    let field =
      field == Replica.gone
      ? Self.goneAsAField
      : field.replacingOccurrences(of: "%", with: "%25", options: .literal)
        .replacingOccurrences(of: "#", with: "%23", options: .literal)
    return key.isEmpty ? field : "\(field)#\(key)"
  }
  /// A field that happens to have the name that takes a card away.
  private static let goneAsAField = "%gone"
}

extension String {
  /// What is before the first separator, and what is after it. An accent that follows the separator does not hide it.
  func cut(at separator: Unicode.Scalar) -> (String, String?) {
    // As bytes, a separator below 128 is never a part of another character.
    guard let at = utf8.firstIndex(of: UInt8(ascii: separator)) else { return (self, nil) }
    return (String(self[..<at]), String(self[utf8.index(after: at)...]))
  }
}
