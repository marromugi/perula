import Foundation

/// One thing to do to what is kept. A button and an agent ask for the same ones.
public enum CardEdit: Equatable, Sendable {
  case add(Card.ID, to: Card.ID?, [Slot: Value])
  case addPocket(Card.ID, to: Card.ID?, name: String)
  /// Nothing where a value is taken out.
  case set(Card.ID, [Slot: Value?])
  case removeRow(Card.ID, CardLabel.ID, row: String)
  /// Which day or days a pocket is about, written on the card it points to. When there is none, `new` is made.
  case date(Card.ID, Value?, under: CardLabel.ID, new: Card.ID = UUID().uuidString)
  /// Out of any pocket when there is nothing to go to.
  case move(Card.ID, to: Card.ID?)
  /// What is in a pocket goes with it, or else to where the pocket was.
  case remove(Card.ID, withContents: Bool)
  case label(CardLabel)
  case person(Person)
  case template(CardTemplate)
  case merge(String, into: String)
}

/// Why something was not done, or what about it should be looked at. It says what would do instead.
public struct CardProblem: Equatable, Sendable {
  public enum Reason: Equatable, Sendable {
    // Not done.
    case noSuchCard, noSuchPerson, noSuchLabel, alreadyThere, notAPocket, insideItself
    /// Who sees a card, or what the app keeps for itself.
    case notSetHere
    case otherKind(needs: ValueKind)
    /// Two labels of different kinds, or two people who both use the app.
    case notAlike
    // Done, and marked.
    case missing
    case tooMany(most: Int)
    case outOfRange(from: Value?, to: Value?)
    case notAChoice([String])
  }
  /// The card, or what in the catalog it is about.
  public var card: String
  public var label: CardLabel.ID?
  public var row: String?
  public var column: CardLabel.ID?
  public var reason: Reason

  public init(
    card: String, label: CardLabel.ID? = nil, row: String? = nil, column: CardLabel.ID? = nil,
    reason: Reason
  ) {
    (self.card, self.label, self.row, self.column) = (card, label, row, column)
    self.reason = reason
  }
}
