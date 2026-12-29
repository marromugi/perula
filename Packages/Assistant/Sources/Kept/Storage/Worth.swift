import Cards
import Foundation

/// What a field of a card holds, in the form that scripts are told it in and that a talk keeps it in.
public nonisolated indirect enum Worth: Codable, Equatable, Sendable {
  case words(String), number(Decimal), flag(Bool), money(Decimal, String), card(Card.ID)
  case list([Worth]), parts([String: Worth])
  /// What was pointed to is not there.
  case nothing

  private static let (amount, currency, card) = ("額", "通貨", "カード")

  public init(from decoder: any Decoder) throws {
    let box = try decoder.singleValueContainer()
    if box.decodeNil() {
      self = .nothing
    } else if let isOn = try? box.decode(Bool.self) {
      self = .flag(isOn)
    } else if let number = try? box.decode(Decimal.self) {
      self = .number(number)
    } else if let words = try? box.decode(String.self) {
      self = .words(words)
    } else if let all = try? box.decode([Worth].self) {
      self = .list(all)
    } else {
      let parts = try box.decode([String: Worth].self)
      switch (parts[Self.amount], parts[Self.currency], parts[Self.card]) {
      case (.number(let amount), .words(let currency), nil) where parts.count == 2:
        self = .money(amount, currency)
      case (nil, nil, .words(let id)) where parts.count == 1: self = .card(id)
      default: self = .parts(parts)
      }
    }
  }
  public func encode(to encoder: any Encoder) throws {
    var box = encoder.singleValueContainer()
    switch self {
    case .words(let words): try box.encode(words)
    case .number(let number): try box.encode(number)
    case .flag(let isOn): try box.encode(isOn)
    case .money(let amount, let currency):
      try box.encode([Self.amount: Worth.number(amount), Self.currency: .words(currency)])
    case .card(let id): try box.encode([Self.card: id])
    case .list(let all): try box.encode(all)
    case .parts(let parts): try box.encode(parts)
    case .nothing: try box.encodeNil()
    }
  }
}
