import Foundation

/// A field the person made for the cards in a note. Values go by its id, so that they stay when it is renamed.
public struct Column: Equatable, Identifiable, Sendable {
  public enum Holds: String, Sendable { case one, each, many }
  public var id: String
  public var name: String
  /// How a new value is asked for. A value written before says itself what it is.
  public var type: String
  public var holds: Holds
  /// Taken off by the person. What was written under it stays.
  public var isHidden: Bool
  public var order: Decimal

  public init(
    id: String = UUID().uuidString, name: String, type: String, holds: Holds = .one,
    isHidden: Bool = false, order: Decimal = 0
  ) {
    (self.id, self.name, self.type) = (id, name, type)
    (self.holds, self.isHidden, self.order) = (holds, isHidden, order)
  }

  /// Written in parts, so that one person can rename it while another takes it off.
  public var written: [Slot: Value] {
    [
      Slot("column.name", id): .text(name), Slot("column.type", id): .text(type),
      Slot("column.holds", id): .text(holds.rawValue), Slot("column.hidden", id): .flag(isHidden),
      Slot("column.order", id): .number(order, unit: nil),
    ]
  }
  init?(id: String, on note: Card) {
    guard case .text(let name) = note[Slot("column.name", id)],
      case .text(let type) = note[Slot("column.type", id)]
    else { return nil }
    let holds: Holds =
      if case .text(let words) = note[Slot("column.holds", id)] {
        .init(rawValue: words) ?? .one
      } else { .one }
    let isHidden = note[Slot("column.hidden", id)] == .flag(true)
    let order: Decimal =
      if case .number(let order, _) = note[Slot("column.order", id)] { order } else { 0 }
    self.init(id: id, name: name, type: type, holds: holds, isHidden: isHidden, order: order)
  }
}
