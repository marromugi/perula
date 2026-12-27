import Foundation

extension Entry {
  public func money(_ book: Notebook) -> Money? {
    book.first(.money).flatMap { values[$0.id] }.flatMap { Money($0.text) }
  }
  /// The total, when it can be split: in whole yen, with lines to split it by.
  public func splittable(_ book: Notebook) -> Decimal? {
    guard items?.isEmpty == false, let money = money(book), money.currency == "JPY",
      money.amount > 0
    else { return nil }
    return money.amount
  }
  public func moment(_ book: Notebook) -> (date: Date, hasTime: Bool)? {
    book.first(.moment).flatMap { values[$0.id] }.flatMap { KeptItem.day($0.text) }
  }
  public func day(_ book: Notebook) -> Date { moment(book)?.date ?? at }
  /// The first place, words or person written in it.
  public func name(_ book: Notebook) -> String? {
    book.shown.lazy.filter { [.place, .text, .person].contains($0.type) }
      .compactMap { values[$0.id]?.text }.first
  }
  public func words(_ book: Notebook) -> String {
    ([request, wordsInPicture] + book.shown.map { values[$0.id]?.text }).compactMap(\.self).joined(
      separator: " ")
  }
  /// A split of another total holds no more.
  public mutating func dropOldSplit(_ book: Notebook) {
    if let split, money(book)?.amount != split.reduce(0, { $0 + $1.amount }) { self.split = nil }
  }
}

/// Why a value may be wrong, for the person to look at before it is kept.
public enum Doubt: Equatable { case notInWords, notYet, twin, unread }

extension NotebooksFile {
  /// The newest first.
  public func entries(_ book: Notebook) -> [Entry] {
    entries.filter { $0.notebook == book.id }.sorted { $0.day(book) > $1.day(book) }
  }
  /// An entry with the same moment and the same amount.
  func twin(of entry: Entry, in book: Notebook) -> Entry? {
    guard let money = entry.money(book), let moment = entry.moment(book) else { return nil }
    return entries(book).first { other in
      guard other.id != entry.id, other.money(book) == money, let its = other.moment(book) else {
        return false
      }
      return its.date == moment.date && its.hasTime == moment.hasTime
    }
  }
  public func doubts(_ entry: Entry, in book: Notebook, now: Date = .now) -> [Field.ID: Doubt] {
    var found: [Field.ID: Doubt] = [:]
    for field in book.shown {
      guard let value = entry.values[field.id] else { continue }
      if field.type == .money, value.source != .said || entry.request != nil,
        let money = Money(value.text)
      {
        let words = value.source == .said ? entry.request : entry.wordsInPicture
        // A refund may be written with any sign, or with none.
        if !Handed.anyNumbers(in: words ?? "").contains(abs(money.amount)) {
          found[field.id] = .notInWords
        }
      }
      if field.type == .moment, let day = KeptItem.day(value.text)?.date {
        if book.isMoney, day > now.addingTimeInterval(86400) {
          found[field.id] = .notYet
        } else if twin(of: entry, in: book) != nil {
          found[field.id] = .twin
        }
      }
    }
    if book.isMoney, let total = book.first(.money), entry.values[total.id] == nil {
      found[total.id] = .unread
    }
    return found
  }
}

extension [KeptItem] {
  /// Each kind with what is in it, the fullest first.
  public var kinds: [(name: String, items: [KeptItem])] {
    Dictionary(grouping: filter { $0.filed?.kind != nil }) { $0.filed?.kind ?? "" }
      .map { (name: $0.key, items: $0.value) }
      .sorted { ($0.items.count, $1.name) > ($1.items.count, $0.name) }
  }
  /// What others of its kind in the project tell and this one does not.
  public func missing(_ item: KeptItem) -> [String] {
    guard let filed = item.filed, let kind = filed.kind, kind != Filed.memo, item.link != nil else {
      return []
    }
    let others = filter {
      $0.id != item.id && $0.filed?.project == filed.project && $0.filed?.kind == kind
    }
    let expected =
      others.isEmpty
      ? [Filed.cost, Filed.place]
      : [Filed.cost, Filed.people, Filed.place].filter { name in
        others.contains { $0.filed?.text(name) != nil }
      }
    return expected.filter { filed.text($0) == nil }
  }
}
