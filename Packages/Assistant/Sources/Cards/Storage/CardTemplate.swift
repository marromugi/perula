import Foundation

/// Which labels the cards of a sort have. It stands on its own, and a pocket points to those it uses.
public struct CardTemplate: Equatable, Identifiable, Sendable {
  public typealias ID = String
  public let id: ID
  public var name: String
  /// What the agent is told when it fills in such a card.
  public var instruction: String
  public var fields: [CardField]
  /// How its cards are shown, but for one that says otherwise itself.
  public var look: CardLook

  public init(
    id: ID = UUID().uuidString, name: String, instruction: String = "", fields: [CardField] = [],
    look: CardLook = CardLook()
  ) {
    (self.id, self.name, self.instruction) = (id, name, instruction)
    (self.fields, self.look) = (fields, look)
  }
}

/// A label as a template has it, or a column of one that holds a table.
public struct CardField: Equatable, Sendable {
  /// The label, and in a table the label of the column after it.
  public struct Path: Hashable, Sendable {
    public var label: CardLabel.ID
    public var column: CardLabel.ID?
    public init(_ label: CardLabel.ID, _ column: CardLabel.ID? = nil) {
      (self.label, self.column) = (label, column)
    }
  }
  public var path: Path
  public var order: Decimal
  /// What a new card starts with.
  public var first: Value?
  /// Taken off. What was written under it stays on the cards.
  public var isHidden: Bool
  public var rules: FieldRules

  public init(
    _ path: Path, order: Decimal = 0, first: Value? = nil, isHidden: Bool = false,
    rules: FieldRules = FieldRules()
  ) {
    (self.path, self.order, self.first) = (path, order, first)
    (self.isHidden, self.rules) = (isHidden, rules)
  }
}

/// What the values under a label should be like. One that is not is kept all the same, and shown as such.
public struct FieldRules: Equatable, Sendable {
  public var isRequired: Bool
  /// How many values there may be.
  public var most: Int?
  /// Both ends are allowed.
  public var from: Value?
  public var to: Value?
  /// The words to choose from. Any when there are none.
  public var choices: [String]

  public init(
    isRequired: Bool = false, most: Int? = nil, from: Value? = nil, to: Value? = nil,
    choices: [String] = []
  ) {
    (self.isRequired, self.most, self.from) = (isRequired, most, from)
    (self.to, self.choices) = (to, choices)
  }
}

extension CardTemplate: Listed {
  static let what = "template"
  var written: [Slot: Value] {
    let own = look.written.merging(
      [.name: .text(name), Slot("instruction"): .text(instruction)]) { $1 }
    return fields.reduce(into: own) { $0.merge($1.written) { _, later in later } }
  }
  init?(id: ID, _ values: [Slot: Value]) {
    guard let name = values[.name]?.words else { return nil }
    self.init(
      id: id, name: name, instruction: values[Slot("instruction")]?.words ?? "",
      fields: CardField.all(in: values), look: CardLook(in: values))
  }
}

extension CardField.Path {
  var written: String { [label, column].compactMap(\.self).joinedParts }
  init?(written: String) {
    let parts = written.parts
    guard (1...2).contains(parts.count), !parts[0].isEmpty else { return nil }
    self.init(parts[0], parts.count == 2 ? parts[1] : nil)
  }
}

extension CardField {
  /// Written the same on a template and on a card that has none.
  public var written: [Slot: Value] {
    let key = path.written
    var all: [Slot: Value] = [
      Slot("field.order", key): .number(order, unit: nil),
      Slot("field.hidden", key): .flag(isHidden),
      Slot("field.required", key): .flag(rules.isRequired),
    ]
    all[Slot("field.first", key)] = first
    all[Slot("field.most", key)] = rules.most.map { .number(Decimal($0), unit: nil) }
    all[Slot("field.from", key)] = rules.from
    all[Slot("field.to", key)] = rules.to
    for (index, choice) in rules.choices.enumerated() {
      all[Slot("field.choice", [key, choice].joinedParts)] = .number(Decimal(index), unit: nil)
    }
    return all
  }

  /// Those written on a template or a card, in order.
  public static func all(in values: [Slot: Value]) -> [CardField] {
    var choices: [String: [(Decimal, String)]] = [:]
    for (slot, value) in values where slot.field == "field.choice" {
      let parts = slot.key.parts
      guard parts.count == 2, let order = value.number else { continue }
      choices[parts[0], default: []].append((order, parts[1]))
    }
    return values.keys.filter { $0.field == "field.order" }.compactMap { slot -> CardField? in
      let key = slot.key
      guard let path = Path(written: key), let order = values[slot]?.number else { return nil }
      return CardField(
        path, order: order, first: values[Slot("field.first", key)],
        isHidden: values[Slot("field.hidden", key)] == .flag(true),
        rules: FieldRules(
          isRequired: values[Slot("field.required", key)] == .flag(true),
          most: values[Slot("field.most", key)]?.number.flatMap { Int("\($0)") },
          from: values[Slot("field.from", key)], to: values[Slot("field.to", key)],
          choices: (choices[key] ?? []).sorted { $0 < $1 }.map(\.1)))
    }.sorted { ($0.order, $0.path.written) < ($1.order, $1.path.written) }
  }
}

/// Several names in one key.
extension [String] {
  var joinedParts: String {
    map {
      $0.replacingOccurrences(of: "%", with: "%25", options: .literal)
        .replacingOccurrences(of: "/", with: "%2F", options: .literal)
    }.joined(separator: "/")
  }
}
extension String {
  var parts: [String] {
    unicodeScalars.split(separator: "/", omittingEmptySubsequences: false).map {
      String(Substring($0)).replacingOccurrences(of: "%2F", with: "/", options: .literal)
        .replacingOccurrences(of: "%25", with: "%", options: .literal)
    }
  }
}
