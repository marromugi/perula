import Foundation

/// An amount in a currency, kept as text like 2480 JPY.
public nonisolated struct Money: Equatable, Sendable {
  public var amount: Decimal
  public var currency: String
  public init?(_ text: String) {
    guard let m = text.wholeMatch(of: /(-?[0-9]+(?:\.[0-9]+)?) ([A-Z]{3})/),
      let amount = Decimal(string: String(m.1))
    else { return nil }
    (self.amount, currency) = (amount, String(m.2))
  }
  public init(amount: Decimal, currency: String) {
    (self.amount, self.currency) = (amount, currency)
  }
  /// One sum for each currency, the most used first.
  public static func total(_ all: [Money]) -> [Money] {
    Dictionary(grouping: all, by: \.currency).sorted {
      ($0.value.count, $1.key) > ($1.value.count, $0.key)
    }.map { .init(amount: $0.value.reduce(0) { $0 + $1.amount }, currency: $0.key) }
  }
}
