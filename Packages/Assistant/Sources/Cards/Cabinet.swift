import Foundation
import Together

/// The cards with what they point to, and the one way to change them. It keeps to the rules of each label, and to what
/// the person has to say first.
public struct Cabinet: Equatable, Sendable {
  public private(set) var book: Book
  public private(set) var catalog: Catalog

  public init(book: Book, catalog: Catalog) { (self.book, self.catalog) = (book, catalog) }

  /// What of a card is not as it was.
  public struct Difference: Equatable, Sendable {
    public var card: Card.ID
    public var slot: Slot
    public var was: Value?
    public var now: Value?
  }
  /// What edits come to, before any of it is done.
  public struct Plan: Sendable {
    /// Of the cards that were there before, those that are taken away are in `removed` alone.
    public var differences: [Difference]
    public var added: Set<Card.ID>
    public var removed: Set<Card.ID>
    /// Why the person has to say so first.
    public var asks: Set<Ask>
    /// What is kept, and should be looked at.
    public var marks: [CardProblem]
    fileprivate var after: Cabinet
    fileprivate var done: Done

    /// Whether the person sees the same in both.
    public func isAsShown(_ other: Plan) -> Bool {
      differences == other.differences && added == other.added && removed == other.removed
        && asks == other.asks
    }
  }
  /// What was done, for the others and the database to hear, and to be taken back.
  public struct Done: Equatable, Sendable {
    public var cards: [Change] = []
    public var listed: [Change] = []
    fileprivate var oldCards: [String: Was] = [:]
    fileprivate var oldListed: [String: Was] = [:]
  }
  /// The words of one thing before and after, by field.
  fileprivate struct Was: Equatable {
    var isNew: Bool
    var fields: [String: Pair]
    struct Pair: Equatable { var before: String?, after: String? }
  }
  public enum Refusal: Error {
    /// Nothing was done. Everything that is wrong is told at once.
    case refused([CardProblem])
    /// Nothing was done yet: the person has to see this first, or what they saw is no longer what it comes to.
    case asks(Plan)
  }

  // MARK: Doing

  /// All of it, or none.
  /// - `shown` is what the person saw when they said yes.
  /// - `isPlan` tells whether a card stands in the calendar.
  /// - `own` are the fields that the app itself writes under no label. An agent's own words never name them.
  @discardableResult
  public mutating func apply(
    _ edits: [CardEdit], shown: Plan? = nil, zone: TimeZone = .current, at: Date = .now,
    own: Set<String> = [], isPlan: (Card) -> Bool = { _ in false }
  ) throws(Refusal) -> (done: Done, marks: [CardProblem]) {
    let plan = try plan(edits, zone: zone, at: at, own: own, isPlan: isPlan)
    guard plan.asks.isEmpty || shown.map(plan.isAsShown) ?? false else { throw .asks(plan) }
    self = plan.after
    return (plan.done, plan.marks)
  }

  public func plan(
    _ edits: [CardEdit], zone: TimeZone = .current, at: Date = .now, own: Set<String> = [],
    isPlan: (Card) -> Bool = { _ in false }
  ) throws(Refusal) -> Plan {
    var work = Work(self, at, own)
    for edit in edits { work.take(edit) }
    guard work.problems.isEmpty else { throw .refused(work.problems) }
    let after = work.now
    var done = work.done
    done.oldCards = Self.words(done.cards, book.replica, after.book.replica)
    done.oldListed = Self.words(done.listed, catalog.replica, after.catalog.replica)

    let (old, new) = (book.reading(), after.book.reading())
    let touched = Set(done.cards.map(\.item))
    var plan = Plan(
      differences: [], added: [], removed: [], asks: [], marks: [], after: after, done: done)
    for id in touched.sorted() {
      switch (old.card(id), new.card(id)) {
      case (nil, let card?):
        plan.added.insert(id)
        plan.differences += Self.differences(nil, card)
      case (_?, nil): plan.removed.insert(id)
      case (let was?, let card?): plan.differences += Self.differences(was, card)
      case (nil, nil): break
      }
    }
    plan.asks = Ask.reasons(touched, old, new, isPlan: isPlan)
    let listed = after.catalog.reading()
    plan.marks = touched.subtracting(plan.removed).sorted().compactMap(new.card).flatMap {
      listed.problems(on: $0, zone: zone)
    }
    return plan
  }

  /// Puts back what was written over, and nothing that was changed since. What was put in is taken away again, unless
  /// someone went on with it.
  @discardableResult
  public mutating func undo(_ done: Done, at: Date = .now) -> Done {
    let before = self
    var back = Done()
    for (id, was) in done.oldCards.sorted(by: { $0.key < $1.key }) {
      let fields = Self.back(was, book.replica, id)
      // Where it was may be gone by now, and then it stays where it is.
      let isLost = fields[Slot.home.written].map { text in
        guard let text, case .card(let home) = Value(written: text) else { return false }
        return book.own(home) == nil && done.oldCards[home] == nil
      }
      back.cards += book.restore(
        id, isLost == true ? fields.filter { $0.key != Slot.home.written } : fields, at: at)
    }
    for (id, was) in done.oldListed.sorted(by: { $0.key < $1.key }) {
      let fields = Self.back(was, catalog.replica, id)
      // A label or a person that a card points to by now is not taken from it, and one that is not does no harm.
      if !was.isNew { back.listed += catalog.restore(id, fields, at: at) }
    }
    back.oldCards = Self.words(back.cards, before.book.replica, book.replica)
    back.oldListed = Self.words(back.listed, before.catalog.replica, catalog.replica)
    return back
  }

  private static func back(_ was: Was, _ replica: Replica, _ id: String) -> [String: String?] {
    let isAsLeft = was.fields.allSatisfy { replica.text(id, $0.key) == $0.value.after }
    if was.isNew {
      let now = Set(replica.fields(id).keys)
      let own = Set(was.fields.filter { $0.value.after != nil }.keys)
      return isAsLeft && now == own ? [Replica.gone: "1"] : [:]
    }
    return was.fields.filter { replica.text(id, $0.key) == $0.value.after }.mapValues(\.before)
  }
  private static func words(_ changes: [Change], _ old: Replica, _ new: Replica) -> [String: Was] {
    changes.reduce(into: [:]) { all, change in
      let id = change.item
      var was = all[id] ?? Was(isNew: old.items[id] == nil, fields: [:])
      for field in change.fields.keys {
        was.fields[field] = .init(before: old.text(id, field), after: new.text(id, field))
      }
      all[id] = was
    }
  }
  private static func differences(_ was: Card?, _ now: Card) -> [Difference] {
    Set((was?.values ?? [:]).keys).union(now.values.keys)
      .filter { was?[$0] != now[$0] }.sorted { $0.written < $1.written }
      .map { Difference(card: now.id, slot: $0, was: was?[$0], now: now[$0]) }
  }

  // MARK: One edit after another

  /// Goes through all of them, also after one could not be done, so that everything that is wrong is known.
  private struct Work {
    var now: Cabinet
    var done = Done()
    var problems: [CardProblem] = []
    private var listed: Catalog.Reading
    private let at: Date
    private let own: Set<String>

    init(_ now: Cabinet, _ at: Date, _ own: Set<String>) {
      (self.now, listed, self.at, self.own) = (now, now.catalog.reading(), at, own)
    }

    private mutating func refuse(
      _ card: String, _ reason: CardProblem.Reason, _ slot: Slot? = nil
    ) {
      let cell = slot.flatMap(CardTable.at)
      let isTable = slot.flatMap { listed.label($0.field) }?.kind == .table
      problems.append(
        CardProblem(
          card: card, label: slot?.field, row: isTable ? cell?.row : nil,
          column: isTable ? cell?.column : nil, reason: reason))
    }
    private mutating func write(_ id: Card.ID, _ values: [Slot: Value?]) {
      done.cards += now.book.set(id, values, at: at)
    }
    /// The one that stands for all that turned out to be the same as it.
    private func card(_ id: Card.ID) -> Card? { now.book.own(id) }

    mutating func take(_ edit: CardEdit) {
      switch edit {
      case .add(let id, let home, let values): add(id, home, values, isPocket: false)
      case .addPocket(let id, let home, let name):
        add(id, home, [.name: .text(name)], isPocket: true)
      case .set(let id, let values):
        guard let card = card(id) else { return refuse(id, .noSuchCard) }
        guard check(id, values) else { return }
        var values = values
        // What a value was known by goes with it.
        for slot in values.keys where slot.field != "source" {
          let source = Slot.source(of: slot)
          if card[source] != nil, values[source] == nil, card[slot] != values[slot] ?? nil {
            values[source] = .some(nil)
          }
        }
        write(id, values)
      case .removeRow(let id, let label, let row):
        guard let card = card(id) else { return refuse(id, .noSuchCard) }
        guard listed.label(label)?.kind == .table else {
          return refuse(id, .noSuchLabel, Slot(label))
        }
        write(id, CardTable.removing(row, under: label, on: card))
      case .date(let id, let value, let label, let new): date(id, value, label, new)
      case .move(let id, let home):
        guard card(id) != nil else { return refuse(id, .noSuchCard) }
        guard isPlace(home, for: id) else { return }
        write(id, [.home: home.map { .card($0) }])
      case .remove(let id, let withContents): remove(id, withContents)
      case .label(let label): list(now.catalog.set(label, at: at))
      case .person(let person): list(now.catalog.set(person, at: at))
      case .template(let template): list(now.catalog.set(template, at: at))
      case .merge(let id, let other):
        let changes = now.catalog.merge(id, into: other, at: at)
        if changes.isEmpty, listed.id(of: id) != listed.id(of: other) {
          refuse(id, .notAlike)
        }
        list(changes)
      }
    }
    private mutating func list(_ changes: [Change]) {
      done.listed += changes
      if !changes.isEmpty { listed = now.catalog.reading() }
    }

    private mutating func add(
      _ id: Card.ID, _ home: Card.ID?, _ values: [Slot: Value], isPocket: Bool
    ) {
      let isBack = now.book.replica.isGone(id)
      guard now.book.replica.items[id] == nil || isBack else { return refuse(id, .alreadyThere) }
      var all = values.mapValues(Optional.some)
      // Put in even when some of it is wrong, so that what comes after is not refused for that alone.
      _ = check(id, all)
      if isPlace(home, for: id) { all[.home] = home.map { .card($0) } }
      if isPocket { all[.pocket] = .flag(true) }
      guard isBack else { return write(id, all) }
      // One that comes back is as it is put in now, and not as it was before it went.
      var fields = now.book.replica.fields(id).mapValues { _ in String?.none }
      fields.updateValue(nil, forKey: Replica.gone)
      for (slot, value) in all { fields.updateValue(value?.written, forKey: slot.written) }
      done.cards += now.book.restore(id, fields, at: at)
    }

    private mutating func isPlace(_ home: Card.ID?, for id: Card.ID) -> Bool {
      guard let home else { return true }
      guard let place = card(home) else { refuse(home, .noSuchCard); return false }
      guard place[.pocket] == .flag(true) else { refuse(home, .notAPocket); return false }
      var (at, seen): (Card.ID?, Set<Card.ID>) = (home, [])
      while let next = at, seen.insert(next).inserted {
        if next == id { refuse(id, .insideItself); return false }
        at = if case .card(let up) = card(next)?[.home] { up } else { nil }
      }
      return true
    }

    private mutating func remove(_ id: Card.ID, _ withContents: Bool) {
      guard let card = card(id) else { return refuse(id, .noSuchCard) }
      if card[.pocket] == .flag(true) {
        let all = now.book.reading()
        if withContents {
          // What is only shown in it is somewhere else, and stays.
          for one in all.cards(in: id, deep: true) where all.isIn(one.id, id) {
            done.cards += now.book.remove(one.id, at: at)
          }
        } else {
          for one in all.cards(in: id) where all.home(of: one.id) == all.id(of: id) {
            write(one.id, [.home: card[.home]])
          }
        }
      }
      done.cards += now.book.remove(id, at: at)
    }

    private mutating func date(
      _ id: Card.ID, _ value: Value?, _ label: CardLabel.ID, _ day: Card.ID
    ) {
      guard let pocket = card(id) else { return refuse(id, .noSuchCard) }
      guard pocket[.pocket] == .flag(true) else { return refuse(id, .notAPocket) }
      let old: Card? = if case .card(let day) = pocket[.date] { card(day) } else { nil }
      let slot = Slot(label)
      guard check(id, [slot: value]) else { return }
      switch (value, old) {
      case (let value?, let old?): take(.set(old.id, [slot: value]))
      case (let value?, nil):
        add(day, id, [slot: value], isPocket: false)
        write(id, [.date: .card(day)])
      case (nil, let old?):
        write(id, [.date: nil])
        // Made for the day alone, it says nothing without it.
        let others = old.values.keys.filter { $0 != slot && listed.label($0.field) != nil }
        if old.name == nil, others.isEmpty {
          done.cards += now.book.remove(old.id, at: at)
        } else {
          take(.set(old.id, [slot: nil]))
        }
      case (nil, nil): write(id, [.date: nil])
      }
    }

    /// Whether every value may be written where it is to be.
    private mutating func check(_ id: Card.ID, _ values: [Slot: Value?]) -> Bool {
      let before = problems.count
      for (slot, value) in values.sorted(by: { $0.key.written < $1.key.written }) {
        guard let label = listed.label(slot.field) else {
          if !own.contains(slot.field), let reason = Self.isOwn(slot, value) {
            refuse(id, reason, slot)
          }
          continue
        }
        guard let value else { continue }
        guard listed.takes(value, at: slot) else {
          refuse(id, need(label, slot), slot)
          continue
        }
        switch value {
        case .card(let to) where card(to) == nil: refuse(id, .noSuchCard, slot)
        case .person(let who) where listed.person(who) == nil: refuse(id, .noSuchPerson, slot)
        default: break
        }
      }
      return problems.count == before
    }
    private func need(_ label: CardLabel, _ slot: Slot) -> CardProblem.Reason {
      guard label.kind == .table else { return .otherKind(needs: label.kind) }
      guard let (_, column) = CardTable.at(slot) else {
        return slot.key.isEmpty ? .otherKind(needs: .table) : .otherKind(needs: .number)
      }
      guard let kind = listed.label(column)?.kind, kind != .table else { return .noSuchLabel }
      return .otherKind(needs: kind)
    }
    /// What is under no label and may be written all the same. Nothing when it may.
    private static func isOwn(_ slot: Slot, _ value: Value?) -> CardProblem.Reason? {
      switch slot.field {
      case Slot.name.field, Slot.template.field:
        value == nil || value?.kind == .text ? nil : .otherKind(needs: .text)
      case Slot.order.field:
        value == nil || value?.kind == .number ? nil : .otherKind(needs: .number)
      case "source": nil
      case let field where field.hasPrefix("field.") || field.hasPrefix(CardLook.prefix): nil
      case Slot.home.field, Slot.same.field, Slot.onlyFor.field, Slot.pocket.field, Slot.date.field,
        "people", "shown", "gone":
        .notSetHere
      default: .noSuchLabel
      }
    }
  }
}

extension Catalog.Reading {
  /// The marks of a card, with what would do instead.
  public func problems(on card: Card, zone: TimeZone) -> [CardProblem] {
    let template = card[.template]?.words
    let rules = Dictionary(
      fields(of: card, by: template).map { ($0.path, $0.rules) }, uniquingKeysWith: { a, _ in a })
    return marks(on: card, by: template, zone: zone).map { mark in
      let rules = rules[mark.path] ?? FieldRules()
      let reason: CardProblem.Reason =
        switch mark.reason {
        case .missing: .missing
        case .tooMany(let most): .tooMany(most: most)
        case .outOfRange: .outOfRange(from: rules.from, to: rules.to)
        case .notAChoice: .notAChoice(rules.choices)
        case .otherKind:
          .otherKind(needs: label(mark.path.column ?? mark.path.label)?.kind ?? .text)
        }
      return CardProblem(
        card: card.id, label: mark.path.label, row: mark.row, column: mark.path.column,
        reason: reason)
    }
  }
}
