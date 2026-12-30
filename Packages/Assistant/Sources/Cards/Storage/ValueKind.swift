import Foundation

/// What a label holds. The names are written down, so they stay as they are.
public enum ValueKind: String, CaseIterable, Sendable {
  case text, number, money, when, place, picture, link, flag, person, card, table
}

extension Value {
  /// Nothing for what a newer version wrote.
  public var kind: ValueKind? {
    switch self {
    case .text: .text
    case .number: .number
    case .money: .money
    case .day, .moment, .instant, .clock, .span: .when
    case .place, .spot: .place
    case .picture: .picture
    case .link: .link
    case .flag: .flag
    case .person: .person
    case .card: .card
    case .unknown: nil
    }
  }
  var words: String? { if case .text(let words) = self { words } else { nil } }
  var number: Decimal? { if case .number(let number, nil) = self { number } else { nil } }
}
