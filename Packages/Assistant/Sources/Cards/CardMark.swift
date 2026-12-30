import Foundation

/// What about a card the person should look at. Worked out from the card each time and not written down, so that it is
/// right after the rules change too.
public struct CardMark: Equatable, Sendable {
  public enum Reason: Equatable, Sendable {
    /// Nothing is there, and something should be.
    case missing
    case tooMany(most: Int)
    case outOfRange
    case notAChoice
    /// Of another kind than its label holds.
    case otherKind
  }
  public var path: CardField.Path
  /// The row, in a table.
  public var row: String?
  public var reason: Reason
}

extension Catalog.Reading {
  /// Whether a value may be written there. This alone is refused: all else is kept, and marked.
  public func takes(_ value: Value, at slot: Slot) -> Bool {
    guard let label = label(slot.field), let kind = value.kind else { return false }
    guard label.kind == .table else { return kind == label.kind }
    guard let (_, column) = CardTable.at(slot) else {
      // The place of a row among the others.
      return !slot.key.isEmpty && slot.key.parts.count == 1 && value.number != nil
    }
    // No table is in a table: no value is of that kind.
    return self.label(column)?.kind == kind
  }

  /// The labels a card has by its template, and those of its own after them. What the card says of one its template
  /// has too is what counts.
  public func fields(of card: Card, by template: CardTemplate.ID?) -> [CardField] {
    // Two labels that were merged are one.
    let one = { (path: CardField.Path) in
      CardField.Path(id(of: path.label), path.column.map { id(of: $0) })
    }
    let own = CardField.all(in: card.values)
    let ownOnes = Dictionary(own.map { (one($0.path), $0) }, uniquingKeysWith: { a, _ in a })
    let shared = template.flatMap { templates[$0] }?.fields ?? []
    var seen: Set<CardField.Path> = []
    return (shared.map { ownOnes[one($0.path)] ?? $0 } + own).filter {
      seen.insert(one($0.path)).inserted && !$0.isHidden
    }
  }

  /// `zone` is whose clocks tell on which day an instant was.
  public func marks(on card: Card, by template: CardTemplate.ID?, zone: TimeZone) -> [CardMark] {
    let fields = fields(of: card, by: template)
    return fields.flatMap { field -> [CardMark] in
      let label = id(of: field.path.label)
      let values = values(of: label, on: card)
      guard let column = field.path.column.map({ id(of: $0) }) else {
        guard labels[label]?.kind == .table else {
          return reasons(field.rules, Array(values.values), labels[label]?.kind, zone)
            .map { CardMark(path: field.path, reason: $0) }
        }
        let rows = Self.rows(values)
        var reasons: [CardMark.Reason] = []
        if field.rules.isRequired, rows.isEmpty { reasons.append(.missing) }
        if let most = field.rules.most, rows.count > most { reasons.append(.tooMany(most: most)) }
        return reasons.map { CardMark(path: field.path, reason: $0) }
      }
      return Self.rows(values).flatMap { row in
        let cells = row.cells.filter { id(of: $0.key) == column }.flatMap(\.value.values)
        return reasons(field.rules, cells, labels[column]?.kind, zone)
          .map { CardMark(path: field.path, row: row.id, reason: $0) }
      }
    }
  }

  /// Rows under two labels that were merged are all rows of the one.
  private static func rows(_ values: [Slot: Value]) -> [CardTable.Row] {
    Dictionary(grouping: values, by: \.key.field).sorted { $0.key < $1.key }.flatMap { _, own in
      CardTable(Dictionary(uniqueKeysWithValues: own.map { ($0.key.key, $0.value) })).rows
    }
  }

  private func reasons(
    _ rules: FieldRules, _ values: [Value], _ kind: ValueKind?, _ zone: TimeZone
  ) -> [CardMark.Reason] {
    var reasons: [CardMark.Reason] = []
    if rules.isRequired, values.allSatisfy({ $0 == .text("") }) { reasons.append(.missing) }
    if let most = rules.most, count(values) > most {
      reasons.append(.tooMany(most: most))
    }
    // What a newer version wrote is not judged here.
    let known = values.filter { $0.kind != nil }
    if let kind, known.contains(where: { $0.kind != kind }) { reasons.append(.otherKind) }
    let right = known.filter { $0.kind == kind }
    if right.contains(where: { !$0.isWithin(rules.from, rules.to, zone) }) {
      reasons.append(.outOfRange)
    }
    if !rules.choices.isEmpty,
      right.contains(where: { $0.words.map { !$0.isEmpty && !rules.choices.contains($0) } ?? false }
      )
    {
      reasons.append(.notAChoice)
    }
    return reasons
  }
  /// Two people who were merged are one.
  private func count(_ values: [Value]) -> Int {
    let people = values.compactMap { if case .person(let who) = $0 { id(of: who) } else { nil } }
    return values.count - people.count + Set(people).count
  }
}

extension Value {
  /// One end of a span.
  private init(day text: String) {
    self = text.contains("T") ? .moment(text, zone: nil) : .day(text)
  }

  /// Not when the two can't be compared, as yen with dollars can't.
  func isWithin(_ from: Value?, _ to: Value?, _ zone: TimeZone) -> Bool {
    switch self {
    case .number(let number, let unit):
      return [(from, true), (to, false)].allSatisfy { end, isFrom in
        guard let end else { return true }
        guard case .number(let end, let other) = end, other == nil || other == unit else {
          return false
        }
        return isFrom ? end <= number : number <= end
      }
    case .money(let amount, let currency):
      return [(from, true), (to, false)].allSatisfy { end, isFrom in
        guard let end else { return true }
        guard case .money(let end, currency) = end else { return false }
        return isFrom ? end <= amount : amount <= end
      }
    case .clock(let time):
      return [(from, true), (to, false)].allSatisfy { end, isFrom in
        guard let end else { return true }
        guard case .clock(let end) = end else { return false }
        return isFrom ? end <= time : time <= end
      }
    case .day, .moment, .instant, .span:
      // A day counts as inside when any minute of it is, and so does a month of which only that is known.
      let (start, end) =
        if case .span(let start, let end, _) = self { (Value(day: start), Value(day: end)) } else {
          (self, self)
        }
      guard let start = start.reach(zone), let end = end.reach(zone) else { return true }
      let isAfter = from.map { $0.reach(zone).map { $0.first <= start.last } ?? false } ?? true
      let isBefore = to.map { $0.reach(zone).map { end.first <= $0.last } ?? false } ?? true
      return isAfter && isBefore
    default: return true
    }
  }

  /// The first minute it may begin and the last it may end, as they are written, so that they compare as words.
  private func reach(_ zone: TimeZone) -> (first: String, last: String)? {
    func whole(_ text: String) -> (String, String) {
      let (low, high) = ("0000-01-01T00:00", "9999-12-31T23:59")
      let count = text.count
      return (text + low.dropFirst(count), text + high.dropFirst(count))
    }
    switch self {
    case .day(let day): return whole(day)
    case .moment(let time, _): return (time, time)
    case .instant(let date):
      let time = String(
        date.formatted(
          Date.ISO8601FormatStyle(timeZone: zone).year().month().day()
            .dateTimeSeparator(.standard).time(includingFractionalSeconds: false)
        ).prefix(16))
      return (time, time)
    default: return nil
    }
  }
}
