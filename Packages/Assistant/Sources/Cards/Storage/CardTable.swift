import Foundation

/// Rows under one label of a card. Each cell is a value of its own, so that two people can change two cells of a row,
/// and there may be any number of rows.
public struct CardTable: Equatable, Sendable {
  public struct Row: Equatable, Identifiable, Sendable {
    public let id: String
    public var order: Decimal
    /// By column. A cell that holds several has a key for each.
    public var cells: [CardLabel.ID: [String: Value]]

    public init(
      id: String = UUID().uuidString, order: Decimal = 0,
      cells: [CardLabel.ID: [String: Value]] = [:]
    ) {
      (self.id, self.order, self.cells) = (id, order, cells)
    }
  }
  public var rows: [Row]

  /// Where a cell is on the card.
  public static func cell(
    _ label: CardLabel.ID, row: String, column: CardLabel.ID, _ key: String = ""
  ) -> Slot {
    Slot(label, ([row, column] + (key.isEmpty ? [] : [key])).joinedParts)
  }
  static func place(_ label: CardLabel.ID, row: String) -> Slot { Slot(label, [row].joinedParts) }

  /// What puts a row on a card.
  public static func written(_ row: Row, under label: CardLabel.ID) -> [Slot: Value] {
    var all = [place(label, row: row.id): Value.number(row.order, unit: nil)]
    for (column, values) in row.cells {
      for (key, value) in values { all[cell(label, row: row.id, column: column, key)] = value }
    }
    return all
  }
  /// What takes a row off a card.
  public static func removing(_ row: String, under label: CardLabel.ID, on card: Card) -> [Slot:
    Value?]
  {
    let slots = card.values.keys.filter { $0.field == label && $0.key.parts.first == row }
    return Dictionary(uniqueKeysWithValues: slots.map { ($0, nil) })
  }
  static func at(_ slot: Slot) -> (row: String, column: CardLabel.ID)? {
    let parts = slot.key.parts
    return (2...3).contains(parts.count) ? (parts[0], parts[1]) : nil
  }

  /// A row is there as long as anything of it is: a cell someone changed while another took the row off is not lost.
  init(_ values: [String: Value]) {
    var rows: [String: Row] = [:]
    for (key, value) in values {
      let parts = key.parts
      var row = rows[parts[0]] ?? Row(id: parts[0])
      switch parts.count {
      case 1: row.order = value.number ?? 0
      case 2: row.cells[parts[1], default: [:]][""] = value
      case 3: row.cells[parts[1], default: [:]][parts[2]] = value
      // Written by a newer version.
      default: continue
      }
      rows[parts[0]] = row
    }
    self.rows = rows.values.sorted { ($0.order, $0.id) < ($1.order, $1.id) }
  }
}

extension Card {
  public func table(_ label: CardLabel.ID) -> CardTable { CardTable(all(label)) }
}
