import Cards
import Foundation

nonisolated extension CardEdits {
  /// What a script would have at the head of a pocket.
  public struct Tallying: Equatable, Sendable {
    /// The note, or a loose thing in the pocket.
    public var id: Card.ID
    /// As `cards.mjs` keeps it. Nothing for the number the app puts there by itself.
    public var tally: String?
    public init(id: Card.ID, tally: String?) { (self.id, self.tally) = (id, tally) }
  }
}

/// The number at the head of a pocket, worked out from the cards as they are.
public nonisolated struct Tally: Decodable, Equatable, Sendable {
  public var label: String
  /// The number in words, and what it is a number of.
  public var text: String, unit: String
  /// What was gone over, in the words of whoever wrote it.
  public var how: String
  /// The cards it is made of, and those left out only because something is not filled in.
  public var counted: [Card.ID], lacking: [Card.ID]

  /// Nothing when it can't be worked out any more, as when no card has the field it takes.
  public init?(told: String) {
    guard let tally = try? JSONDecoder().decode(Self.self, from: Data(told.utf8)) else {
      return nil
    }
    self = tally
  }
}
