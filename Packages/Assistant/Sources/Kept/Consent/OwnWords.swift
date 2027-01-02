import Cards
import Foundation
import Together

/// What is on a card beyond what every version tells of: facts under names of the person's own, and the memos. Only the one a project is used with is told of it, one field for each.
public struct OwnWords: Equatable {
  /// By field, as it is told.
  public private(set) var words: [String: String] = [:]
  /// Whether the card itself could be read. The article is on it alone.
  private let isCardRead: Bool

  static let (fact, piece) = ("fact.", "piece.")
  static func has(_ field: String) -> Bool {
    field.hasPrefix(piece)
      || field.hasPrefix(fact) && !Filed.names.contains(String(field.dropFirst(fact.count)))
  }

  /// No `card` while the cards can't be read, or are not yet as the two have them.
  public init(_ item: KeptItem, on card: Card?) {
    isCardRead = card != nil
    for fact in item.filed?.facts ?? [] where Self.has(Self.fact + fact.name) {
      words[Self.fact + fact.name] = fact.shared
    }
    for row in card?.table(AppLabel.body.id).rows ?? [] {
      words[Self.piece + row.id] = Piece(row)?.written
    }
  }

  /// What the two are to have of it. A field that is not among them stays as they have it. `mayPoint` tells whether the
  /// other may know of a card.
  func told(
    _ known: [String: String], held: [String: String], mayPoint: (Card.ID) -> Bool
  ) -> [String: String?] {
    var all: [String: String?] = [:]
    for (field, word) in words where held[field] != Self.kept(word) {
      if field.hasPrefix(Self.piece), case .card(let id)? = Piece(written: word)?.what,
        !mayPoint(id)
      {
        continue
      }
      all[field] = word
    }
    for (field, word) in known where Self.has(field) && words[field] == nil && held[field] == nil {
      guard field.hasPrefix(Self.piece) else { all[field] = .some(nil); continue }
      // Only what could have been put on the card here can have been taken off it.
      guard isCardRead, let piece = Piece(written: word) else { continue }
      if case .card(let id) = piece.what, !mayPoint(id) { continue }
      all[field] = .some(nil)
    }
    return all
  }

  /// Whether only the place of a piece is another.
  public static func isMoved(_ field: String, from old: String?, to new: String?) -> Bool {
    guard field.hasPrefix(piece), let old, let new else { return false }
    return kept(old) == kept(new)
  }
  /// A word without its place among the others: to move a piece is not to write it.
  static func kept(_ word: String) -> String { Piece(written: word)?.written(at: 0) ?? word }
}

/// One piece of an article, as others are told of it: its place, what it is, and the words. A picture is not told of.
private struct Piece {
  var order: Decimal
  var what: Article.Piece.What

  init?(_ row: CardTable.Row) {
    let piece = Article.Piece(row)
    // One that nothing is written in yet, or that is being written anew.
    guard !piece.isBlank else { return nil }
    switch piece.what {
    case .heading, .words, .card: (order, what) = (row.order, piece.what)
    case .picture, .unknown: return nil
    }
  }
  init?(written: String) {
    let parts = written.split(separator: "|", maxSplits: 2, omittingEmptySubsequences: false)
      .map(String.init)
    guard parts.count == 3, let order = Decimal(string: parts[0]) else { return nil }
    switch parts[1] {
    case "heading": what = .heading(parts[2])
    case "text": what = .words(parts[2])
    case "card" where !parts[2].isEmpty: what = .card(parts[2])
    default: return nil
    }
    self.order = order
  }
  var written: String? { written(at: order) }
  func written(at order: Decimal) -> String? {
    switch what {
    case .heading(let words): "\(order)|heading|\(words)"
    case .words(let words): "\(order)|text|\(words)"
    case .card(let id): "\(order)|card|\(id)"
    case .picture, .unknown: nil
    }
  }
}

extension SharedProject {
  /// Whether the other is told of more than every version tells.
  public var tellsOwnWords: Bool { access == .edit && isBook != true && !isEnded }

  /// Holds back what was written before any of it was told, until the person shows it or writes it anew. Done once.
  public mutating func holdBack(_ all: [UUID: OwnWords]) {
    guard heldBack == nil else { return }
    heldBack = all.mapValues { $0.words.mapValues(OwnWords.kept) }.filter { !$0.value.isEmpty }
  }
  /// Holds back what was written on things the other could not see. What `holdBack` has not been done for yet, it does.
  mutating func holdBackMore(_ all: [UUID: OwnWords]) {
    for (id, own) in all where heldBack != nil && !own.words.isEmpty {
      heldBack?[id] = own.words.mapValues(OwnWords.kept)
    }
  }
  /// Whether any of it is still held back.
  public func holdsBack(_ id: UUID, _ own: OwnWords) -> Bool {
    guard let held = heldBack?[id] else { return false }
    return own.words.contains { held[$0.key] == OwnWords.kept($0.value) }
  }
  public mutating func showHeldBack(_ id: UUID) { heldBack?[id] = nil }
  /// What was written anew is held back no more, also when it becomes again what it was.
  mutating func release(_ id: UUID, _ own: OwnWords) {
    guard let held = heldBack?[id] else { return }
    let still = held.filter { field, word in
      own.words[field].map { OwnWords.kept($0) == word } ?? true
    }
    heldBack?[id] = still.isEmpty ? nil : still
  }

  /// The names of the person's own that the two have facts under, the emptied ones too. Not those under which something
  /// is held back here, or it would be written over.
  public func ownFacts(of id: UUID, on item: KeptItem?) -> Set<String> {
    let here = Set((item?.filed?.facts ?? []).map { OwnWords.fact + $0.name })
    let held = (heldBack?[id] ?? [:]).filter { here.contains($0.key) }
    return Set(
      (replica.items["item:\(id)"] ?? [:]).keys.filter {
        $0.hasPrefix(OwnWords.fact) && OwnWords.has($0) && held[$0] == nil
      }.map { String($0.dropFirst(OwnWords.fact.count)) })
  }
  /// Takes the writers from the stamps, when none were written down yet. Done before anything more is taken in, since an
  /// older version of the other puts its stamp on all memos of a thing when it adds one.
  public mutating func beginWriters() {
    if theirMemos == nil, tellsOwnWords { theirMemos = toldByOther }
  }
  /// Writes down whose the memos on a thing are, before what came is put on its card. What is on it already was written
  /// here or is known to be the other's, whoever told of it last.
  public mutating func noteWriters(on id: UUID, here: Set<Article.Piece.ID>) {
    guard tellsOwnWords else { return }
    var theirs = theirMemos ?? toldByOther
    for (field, word) in replica.items["item:\(id)"] ?? [:]
    where field.hasPrefix(OwnWords.piece) && word.text != nil && word.stamp.by != replica.me {
      let memo = String(field.dropFirst(OwnWords.piece.count))
      if !here.contains(memo) { theirs.insert(memo) }
    }
    theirMemos = theirs
  }
  private var toldByOther: Set<Article.Piece.ID> {
    Set(
      replica.items.values.joined().lazy.filter {
        $0.key.hasPrefix(OwnWords.piece) && $0.value.stamp.by != replica.me
      }.map { String($0.key.dropFirst(OwnWords.piece.count)) })
  }
  public func isTheirs(_ memo: Article.Piece.ID) -> Bool {
    (theirMemos ?? toldByOther).contains(memo)
  }
  /// Whether the other wrote the words every version has for a thing, as they are now.
  public func isTheirNote(_ note: String, on id: UUID) -> Bool {
    let word = replica.items["item:\(id)"]?["note"]
    return !isEnded && word.map { $0.text == note && $0.stamp.by != replica.me } ?? false
  }
  /// The words of a memo among the fields that were changed, when it was not taken off.
  public func memo(in changed: Set<String>, on id: UUID) -> String? {
    changed.sorted().lazy.filter { $0.hasPrefix(OwnWords.piece) }.compactMap {
      guard let text = replica.text("item:\(id)", $0), let piece = Piece(written: text) else {
        return nil
      }
      return Article.Piece(piece.what).words
    }.first
  }
  /// What makes the article on a card what the two have. `isThere` tells whether a card is kept here.
  public func articleEdits(on card: Card, isThere: (Card.ID) -> Bool) -> [CardEdit] {
    let label = AppLabel.body.id
    let rows = Dictionary(
      card.table(label).rows.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    var edits: [CardEdit] = [], values: [Slot: Cards.Value?] = [:]
    for (field, word) in (replica.items["item:\(card.id)"] ?? [:]).sorted(by: { $0.key < $1.key })
    where field.hasPrefix(OwnWords.piece) {
      let id = String(field.dropFirst(OwnWords.piece.count))
      guard let text = word.text else {
        if rows[id] != nil { edits.append(.removeRow(card.id, label, row: id)) }
        continue
      }
      guard let piece = Piece(written: text), let (column, value) = Article.cell(piece.what)
      else { continue }
      if case .card(let to) = piece.what, !isThere(to) { continue }
      var order = piece.order
      // A version that knows of no memos gives them other places when it writes, and they keep their time here.
      if let old = rows[id]?.order, old >= Article.Piece.firstTime, order < Article.Piece.firstTime
      {
        order = old
      }
      if rows[id].flatMap(Piece.init)?.written == piece.written(at: order) { continue }
      for other in Article.columns where other != column {
        let slot = CardTable.cell(label, row: id, column: other.id)
        if card[slot] != nil { values[slot] = .some(nil) }
      }
      let row = CardTable.Row(id: id, order: order, cells: [column.id: ["": value]])
      values.merge(CardTable.written(row, under: label).mapValues(Optional.some)) { $1 }
    }
    if !values.isEmpty {
      edits.append(.set(card.id, values))
    }
    return edits
  }
}
