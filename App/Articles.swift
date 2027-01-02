import Kept
import SwiftUI

/// The memos on the things that are kept, and what was in the articles there were before. All of it lies on their cards,
/// which the stores know nothing of.
@Observable final class Articles {
  static let shared = Articles()
  /// Goes up with every change, as the cards tell no one.
  private var turn = 0
  /// A name or a value is being changed right now, or a notebook searched.
  var isWriting = false
  private init() {}

  private var keeper: Keeper? { Safekeeping.shared.keeper }
  /// There is nowhere to write as long as all is still in the files.
  var isReady: Bool { keeper != nil }

  func article(on id: KeptItem.ID) -> Article {
    _ = turn
    return keeper?.contents.book.own(id.uuidString).map(Article.init(on:)) ?? Article()
  }
  /// What a script wrote, without the cards that are gone by now.
  func article(_ writing: CardEdits.Writing) -> Article? {
    guard let book = keeper?.contents.book, let card = book.own(writing.id) else { return nil }
    let id = UUID(uuidString: writing.id)
    var article = writing.article(on: card) { memo in
      id.map { Sharing.shared.isTheirs(memo, on: $0) } ?? false
    }
    let old = Set(Article(on: card).pieces)
    article.pieces.removeAll { piece in
      guard case .card(let id) = piece.what, !old.contains(piece) else { return false }
      return book.own(id) == nil
    }
    return article
  }
  func pictures(on ids: [KeptItem.ID]) -> [String] {
    ids.flatMap { article(on: $0).pictures }
  }

  /// Whatever is on something beyond what the stores know, for those it is shared with.
  func words(on item: KeptItem, isBehind: Bool = false) -> OwnWords {
    OwnWords(item, on: isBehind ? nil : keeper?.contents.book.own(item.id.uuidString))
  }
  /// Makes the article what the other has made of it. False when that could not be written.
  func take(_ id: KeptItem.ID, from space: SharedProject) -> Bool {
    guard let keeper else { return true }
    let book = keeper.contents.book
    guard let card = book.own(id.uuidString) else { return true }
    let edits = space.articleEdits(on: card) { book.own($0) != nil }
    guard !edits.isEmpty else { return true }
    guard (try? keeper.apply(edits)) != nil else { return false }
    turn += 1
    return true
  }

  /// All of it or none, and gives the way back.
  func write(_ articles: [(id: KeptItem.ID, article: Article)]) -> (() -> Bool)? {
    guard !articles.isEmpty else { return { true } }
    guard let keeper else { return nil }
    let book = keeper.contents.book
    let written = articles.compactMap { one in
      book.own(one.id.uuidString).map { (card: $0, article: one.article) }
    }
    guard written.count == articles.count,
      let done = try? keeper.apply(written.flatMap { $0.article.edits(on: $0.card) })
    else { return nil }
    let gone = written.flatMap { card, article in
      let kept = Set(article.pictures)
      return Article(on: card).pictures.filter { !kept.contains($0) }
    }
    turn += 1
    Safekeeping.leave(gone, of: .things)
    return { [weak self] in
      guard (try? keeper.undo(done)) != nil else { return false }
      self?.turn += 1
      return true
    }
  }
}
