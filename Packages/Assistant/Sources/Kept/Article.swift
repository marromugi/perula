import Cards
import Foundation

/// What is written on a card as an article: headings, words, pictures and other cards, one after another. Each is a row
/// of its own, so that one can be put right without the others.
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
    public init(id: String = UUID().uuidString, _ what: What) { (self.id, self.what) = (id, what) }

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
        let place = CardTable.Row(id: piece.id, order: Decimal(index))
        values.merge(CardTable.written(place, under: Self.label).mapValues(Optional.some)) { $1 }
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
    // What is a shop or a link stays one, with an article on it.
    let article = OwnTemplate.article.value
    if !pieces.isEmpty, card[.template] == nil { values[.template] = article }
    if pieces.isEmpty, card[.template] == article { values[.template] = .some(nil) }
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

extension Article.Piece {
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
    self.init(id: row.id, what ?? .unknown)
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
  public func article(on card: Card) -> Article {
    let old = Dictionary(
      Article(on: card).pieces.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    return Article(
      body.compactMap { piece in
        let what: Article.Piece.What? =
          piece.heading.map { .heading($0) } ?? piece.text.map { .words($0) }
          ?? piece.card.map { .card($0) }
        // One that is gone by now, and that nothing new is said of, stays gone.
        let was = piece.id.flatMap { old[$0] }
        guard let what = what ?? was?.what else { return nil }
        return Article.Piece(id: was?.id ?? UUID().uuidString, what)
      })
  }
}
