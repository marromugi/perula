import Foundation

/// How a card is shown. A template has one, and a card may have its own over it. It is no value of the card, so nothing
/// that looks for, counts or adds up what cards hold finds it.
public struct CardLook: Equatable, Sendable {
  /// How it stands among others in a pocket. Written down, so the names stay as they are.
  public enum Form: String, CaseIterable, Sendable { case row, picture, figure, text, map, check }

  /// The name of its form. One of a newer version stays as it is.
  public var form: String?
  /// The label that comes first and largest when the card is opened.
  public var top: CardLabel.ID?
  /// The labels from the top. Those not named here come after.
  public var order: [CardLabel.ID]
  /// Which labels are shown. One not named here is.
  public var shown: [CardLabel.ID: Bool]

  public init(
    form: String? = nil, top: CardLabel.ID? = nil, order: [CardLabel.ID] = [],
    shown: [CardLabel.ID: Bool] = [:]
  ) {
    (self.form, self.top, self.order, self.shown) = (form, top, order, shown)
  }

  /// Nothing where none is said, or one that this version can't draw. The kinds of its values tell it then.
  public var drawn: Form? { form.flatMap(Form.init) }

  /// This one, and `base` wherever this one says nothing.
  public func over(_ base: CardLook) -> CardLook {
    CardLook(
      form: form ?? base.form, top: top ?? base.top, order: order.isEmpty ? base.order : order,
      shown: base.shown.merging(shown) { $1 })
  }
}

extension CardLook {
  static let prefix = "look."
  private static let form = Slot("look.form"), top = Slot("look.top")

  /// Written the same on a template and on a card.
  public var written: [Slot: Value] {
    var all: [Slot: Value] = [:]
    all[Self.form] = form.map { .text($0) }
    all[Self.top] = top.map { .text($0) }
    for (index, label) in order.enumerated() {
      all[Slot("look.order", label)] = .number(Decimal(index), unit: nil)
    }
    for (label, isShown) in shown { all[Slot("look.shown", label)] = .flag(isShown) }
    return all
  }
  /// What to write on a card to give it this look in place of the one it has.
  public func written(over old: CardLook) -> [Slot: Value?] {
    old.written.mapValues { _ in nil }.merging(written.mapValues(Optional.some)) { $1 }
  }
  public init(in values: [Slot: Value]) {
    var order: [(Decimal, CardLabel.ID)] = [], shown: [CardLabel.ID: Bool] = [:]
    for (slot, value) in values {
      switch (slot.field, value) {
      case ("look.order", .number(let place, _)): order.append((place, slot.key))
      case ("look.shown", .flag(let isShown)): shown[slot.key] = isShown
      default: break
      }
    }
    self.init(
      form: values[Self.form]?.words, top: values[Self.top]?.words,
      order: order.sorted { $0 < $1 }.map(\.1), shown: shown)
  }
}

extension Catalog.Reading {
  /// How the card is shown: as it says itself, and as its template does where it says nothing.
  public func look(of card: Card) -> CardLook {
    let base = card[.template]?.words.flatMap { templates[$0] }?.look ?? CardLook()
    return CardLook(in: card.values).over(base)
  }
}
