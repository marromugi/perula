import Cards
import Foundation

/// What is written on a card: memos, and the headings, words, pictures and other cards of the articles there were before
/// them. Each is a row of its own, so that one can be put right without the others.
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
    fileprivate static let firstTime: Decimal = 100_000_000_000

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

  public init(on card: Card) {
    pieces = card.table(Self.label).rows.map(Piece.init)
  }
  /// Each piece has something in one of them.
  static let columns = [AppLabel.heading, .text, .picture, .about]

  /// What makes this of what is on the card. Only what is not so already is written.
  public func edits(on card: Card) -> [CardEdit] {
    let rows = card.table(Self.label).rows, old = Article(on: card).pieces
    let before = Dictionary(old.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    let kept = Set(pieces.map(\.id))
    var edits = rows.filter { !kept.contains($0.id) }.map {
      CardEdit.removeRow(card.id, Self.label, row: $0.id)
    }
    let isInOrder = old.map(\.id).filter(kept.contains) == pieces.map(\.id)
    var values: [Slot: Cards.Value?] = [:]
    for (index, piece) in pieces.enumerated() {
      if !isInOrder || before[piece.id] == nil {
        let order = piece.at.map(Piece.place) ?? Decimal(index)
        if !rows.contains(where: { $0.id == piece.id && $0.order == order }) {
          let place = CardTable.Row(id: piece.id, order: order)
          values.merge(CardTable.written(place, under: Self.label).mapValues(Optional.some)) { $1 }
        }
      }
      guard before[piece.id]?.what != piece.what, let (column, value) = Self.cell(piece.what) else {
        continue
      }
      for other in Self.columns {
        let slot = CardTable.cell(Self.label, row: piece.id, column: other.id)
        if other == column {
          values[slot] = value
        } else if card[slot] != nil {
          values[slot] = .some(nil)
        }
      }
    }
    // A thing with memos is what it was without them.
    if pieces.isEmpty, card[.template] == OwnTemplate.article.value {
      values[.template] = .some(nil)
    }
    if !values.isEmpty { edits.append(.set(card.id, values)) }
    return edits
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
  /// What a script would have an article be, from the top. A piece told by its id alone stays as it is.
  public struct Writing: Equatable, Sendable {
    public struct Piece: Decodable, Equatable, Sendable {
      public var id: String?
      public var heading: String?
      public var text: String?
      public var card: Card.ID?
    }
    public var id: Card.ID
    public var body: [Piece]
  }
}

extension CardEdits.Writing {
  /// What is new becomes memos of now, in the order it was said. What is not the person's stays as it is.
  public func article(
    on card: Card, at now: Date = .now, isTheirs: (Article.Piece.ID) -> Bool = { _ in false }
  ) -> Article {
    let old = Dictionary(
      Article(on: card).pieces.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    let named = Set(body.compactMap(\.id))
    let left = Article(on: card).pieces.filter { isTheirs($0.id) && !named.contains($0.id) }
    return Article(
      left
        + body.enumerated().compactMap { index, piece in
          let what: Article.Piece.What? =
            piece.heading.map { .heading($0) } ?? piece.text.map { .words($0) }
            ?? piece.card.map { .card($0) }
          // One that is gone by now, and that nothing new is said of, stays gone.
          let was = piece.id.flatMap { old[$0] }
          if let was, isTheirs(was.id) { return was }
          guard let what = what ?? was?.what else { return nil }
          guard let was else {
            return Article.Piece(at: now.addingTimeInterval(Double(index) / 1000), what)
          }
          return Article.Piece(id: was.id, at: was.at, what)
        })
  }
}
