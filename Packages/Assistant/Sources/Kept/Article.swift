import Cards
import Foundation

/// What is written on a card: memos, and the headings, words, pictures and other cards of the articles there were before
/// them. A memo is a card of its own, and a piece of an article a row, so that one can be put right without the others.
public struct Article: Equatable, Sendable {
  public struct Piece: Hashable, Identifiable, Sendable {
    public enum What: Hashable, Sendable {
      case heading(String), words(String), picture(String)
      /// Another card, which is shown and not held.
      case card(Card.ID)
      /// Of a newer version. It stays where it is.
      case unknown
    }
    public var id: String
    public var what: What
    /// When a memo was written. A piece of an article has only its place among the others.
    public let at: Date?
    public init(id: String = UUID().uuidString, at: Date? = nil, _ what: What) {
      (self.id, self.what) = (id, what)
      self.at = at.map { Self.date(Self.place($0)) }
    }

    /// A memo's place is its time in milliseconds, which every version takes for a place and passes on.
    static func place(_ at: Date) -> Decimal {
      Decimal((at.timeIntervalSince1970 * 1000).rounded())
    }
    fileprivate static func date(_ place: Decimal) -> Date {
      Date(timeIntervalSince1970: (place as NSDecimalNumber).doubleValue / 1000)
    }
    /// No article has as many pieces as this. As a time it is in 1973.
    static let firstTime: Decimal = 100_000_000_000

    public var picture: String? { if case .picture(let file) = what { file } else { nil } }
    /// Nothing is written in it.
    public var isBlank: Bool {
      switch what {
      case .heading(let words), .words(let words): words.allSatisfy(\.isWhitespace)
      default: false
      }
    }
  }
  public var pieces: [Piece]
  public init(_ pieces: [Piece] = []) { self.pieces = pieces }

  public var pictures: [String] { pieces.compactMap(\.picture) }

  private static let label = AppLabel.body.id

  /// The card is to be as `Book.withMemos` has it.
  public init(on card: Card) {
    pieces = card.table(Self.label).rows.map(Piece.init)
  }
  /// Each piece has something in one of them.
  static let columns = [AppLabel.heading, .text, .picture, .about]

  /// What makes this of what is on the card. Only what is not so already is written.
  public func edits(on card: Card) -> [CardEdit] {
    let rows = card.table(Self.label).rows, old = Article(on: card).pieces
    let before = Dictionary(old.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    let orders = Dictionary(rows.map { ($0.id, $0.order) }, uniquingKeysWith: { a, _ in a })
    let kept = Set(pieces.map(\.id))
    var edits = rows.filter { !kept.contains($0.id) }.flatMap { Self.removal(of: $0.id, on: card) }
    for (index, piece) in pieces.enumerated() where before[piece.id]?.what != piece.what {
      // What is there keeps its place, or the other would be told of it as if it was written anew.
      let order = orders[piece.id] ?? piece.at.map(Piece.place) ?? Decimal(index)
      edits += Self.writing(piece.what, of: piece.id, at: order, on: card)
    }
    // A thing with memos is what it was without them.
    if pieces.isEmpty, card[.template] == OwnTemplate.article.value {
      edits.append(.set(card.id, [.template: nil]))
    }
    return edits
  }

  // MARK: Where it lies

  /// A card of its own is made for what was written at a time. Whatever lies as a row already stays one here.
  static func writing(
    _ what: Piece.What, of id: Piece.ID, at order: Decimal, on card: Card
  ) -> [CardEdit] {
    guard let (column, value) = cell(what) else { return [] }
    let pointer = OwnSlot.memo(id)
    if case .card(let memo) = card[pointer] {
      var values: [Slot: Cards.Value?] = [.order: .number(order, unit: nil)]
      for other in columns { values[other.slot] = .some(other == column ? value : nil) }
      return [.set(memo, values)]
    }
    let isThere = card.table(label).rows.contains { $0.id == id }
    if !isThere, let memo = memo(what, of: id, at: order, on: card.id) {
      return [.add(memo.id, to: nil, memo.values), .set(card.id, [pointer: .card(memo.id)])]
    }
    let row = CardTable.Row(id: id, order: order, cells: [column.id: ["": value]])
    var values = CardTable.written(row, under: label).mapValues(Optional.some)
    for other in columns where other != column {
      let slot = CardTable.cell(label, row: id, column: other.id)
      if card[slot] != nil { values[slot] = .some(nil) }
    }
    return [.set(card.id, values)]
  }
  static func removal(of id: Piece.ID, on card: Card) -> [CardEdit] {
    let pointer = OwnSlot.memo(id)
    guard case .card(let memo) = card[pointer] else { return [.removeRow(card.id, label, row: id)] }
    return [.set(card.id, [pointer: nil]), .remove(memo, withContents: false)]
  }
  /// The card of a memo. Nothing for what is no memo.
  static func memo(
    _ what: Piece.What, of id: Piece.ID, at order: Decimal, on thing: Card.ID
  ) -> (id: Card.ID, values: [Slot: Cards.Value])? {
    guard order >= Piece.firstTime, let (column, value) = cell(what) else { return nil }
    switch what {
    case .heading, .words: break
    case .picture, .card, .unknown: return nil
    }
    // Someone else may have given the piece its id, and it must never come to be that of another card.
    return (
      "\(thing)/\(id)",
      [OwnSlot.was: Was.memo.value, .order: .number(order, unit: nil), column.slot: value]
    )
  }
  static func cell(_ what: Piece.What) -> (AppLabel, Cards.Value)? {
    switch what {
    case .heading(let words): (.heading, .text(words))
    case .words(let words): (.text, .text(words))
    case .picture(let file): (.picture, .picture(file))
    case .card(let id): (.about, .card(id))
    case .unknown: nil
    }
  }
}

extension Book {
  /// A card with the memos on it, each as a row of what is written on it.
  public func withMemos(_ id: Card.ID) -> Card? {
    guard var card = own(id) else { return nil }
    for (piece, pointer) in card.all(OwnSlot.memos) {
      guard case .card(let id) = pointer, let memo = own(id),
        case .number(let order, _) = memo[.order]
      else { continue }
      var row = CardTable.Row(id: piece, order: order)
      for column in Article.columns {
        if let value = memo[column.slot] { row.cells[column.id] = ["": value] }
      }
      card.values.merge(CardTable.written(row, under: AppLabel.body.id)) { $1 }
    }
    return card
  }
  /// The cards of the memos on one.
  func memos(on id: Card.ID) -> [Card.ID] {
    (own(id)?.all(OwnSlot.memos) ?? [:]).values.compactMap {
      if case .card(let memo) = $0 { memo } else { nil }
    }.sorted()
  }
}

extension Article {
  /// From the newest memo on, and after those what was in an article, from its top. Pictures are not among them.
  public var memos: [Piece] {
    let read = pieces.filter { piece in
      switch piece.what {
      case .heading, .words: !piece.isBlank
      case .card: true
      case .picture, .unknown: false
      }
    }
    return read.filter { $0.at != nil }.reversed() + read.filter { $0.at == nil }
  }
}

extension Article.Piece {
  /// What can be written anew.
  public var words: String? {
    switch what {
    case .heading(let words), .words(let words): words
    default: nil
    }
  }
  /// The same piece with other words.
  public func saying(_ words: String) -> Self {
    if case .heading = what {
      Self(id: id, at: at, .heading(words))
    } else {
      Self(id: id, at: at, .words(words))
    }
  }

  init(_ row: CardTable.Row) {
    let what: What? = Article.columns.lazy.compactMap {
      switch ($0, row.cells[$0.id]?[""]) {
      case (.heading, .text(let words)?): .heading(words)
      case (.text, .text(let words)?): .words(words)
      case (.picture, .picture(let file)?): .picture(file)
      case (.about, .card(let id)?): .card(id)
      default: nil
      }
    }.first
    self.init(
      id: row.id, at: row.order >= Self.firstTime ? Self.date(row.order) : nil, what ?? .unknown)
  }
}

nonisolated extension CardEdits {
  /// What a script would do to the memos on a card. Those it says nothing of stay as they are.
  public struct Writing: Equatable, Sendable {
    public struct Memo: Decodable, Equatable, Sendable {
      /// A new one has none.
      public var id: String?
      public var text: String
    }
    public var id: Card.ID
    public var memos: [Memo]
    public var gone: [String]
  }
}

extension CardEdits.Writing {
  /// What is new is of now, in the order it was said. What is not the person's stays as it is.
  public func article(
    on card: Card, at now: Date = .now, isTheirs: (Article.Piece.ID) -> Bool = { _ in false }
  ) -> Article {
    var article = Article(on: card)
    article.pieces.removeAll { gone.contains($0.id) && !isTheirs($0.id) }
    for (index, memo) in memos.enumerated() {
      guard let id = memo.id else {
        article.pieces.append(
          .init(at: now.addingTimeInterval(Double(index) / 1000), .words(memo.text)))
        continue
      }
      // One that is gone by now stays gone.
      guard !isTheirs(id), let place = article.pieces.firstIndex(where: { $0.id == id }) else {
        continue
      }
      article.pieces[place] = article.pieces[place].saying(memo.text)
    }
    return article
  }
}
