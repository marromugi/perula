import Kept
import PhotosUI
import SwiftUI

/// What is written on the things that are kept. It lies on their cards, which the stores know nothing of.
@Observable final class Articles {
  static let shared = Articles()
  /// Goes up with every change, as the cards tell no one.
  private var turn = 0
  /// One is being written in right now, or a value that is laid in a pocket, or what a notebook is searched for.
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
    var article = writing.article(on: card)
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

/// The article on something, from the top. Each piece is put right where it stands.
struct ArticleView: View {
  let item: KeptItem
  private let articles = Articles.shared, bag = Bag.shared
  @State private var picked: PhotosPickerItem?
  @State private var isPicking = false
  @State private var opened: KeptItem?
  @FocusState private var writing: Article.Piece.ID?

  init(item: KeptItem) { self.item = item }

  var body: some View {
    if articles.isReady {
      let pieces = articles.article(on: item.id).pieces
      VStack(alignment: .leading, spacing: 16) {
        ForEach(pieces) { row($0, in: pieces) }
        Menu {
          Button(.articleHeading, systemImage: "textformat.size") { add(.heading("")) }
          Button(.articleText, systemImage: "text.alignleft") { add(.words("")) }
          Button(.articlePicture, systemImage: "photo") { isPicking = true }
        } label: {
          Label(pieces.isEmpty ? .articleAdd : .articleAddMore, systemImage: "plus")
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(.rect)
        }
        .font(.subheadline.weight(.semibold))
        .accessibilityIdentifier("addToArticle")
        OwnWordsSeen(item: item, hasPictures: pieces.contains { $0.picture != nil })
      }
      .photosPicker(isPresented: $isPicking, selection: $picked, matching: .images)
      .onChange(of: picked) { _, new in
        guard let new else { return }
        picked = nil
        Task { await take(new) }
      }
      // One that nothing was written in, or all was taken out of, goes.
      .onChange(of: writing) { old, new in
        if let old { clear([old]) }
        articles.isWriting = new != nil
      }
      .toolbar {
        if writing != nil {
          ToolbarItemGroup(placement: .keyboard) {
            Spacer()
            Button(.actionDone) { writing = nil }
          }
        }
      }
      .onDisappear {
        articles.isWriting = false
        clear(articles.article(on: item.id).pieces.map(\.id))
      }
      .sheet(item: $opened) { KeptView(kept: bag, now: Now.shared, id: $0.id) }
    }
  }

  private func row(_ piece: Article.Piece, in pieces: [Article.Piece]) -> some View {
    HStack(alignment: .top, spacing: 8) {
      shown(piece).frame(maxWidth: .infinity, alignment: .leading)
      Menu(.actionMore, systemImage: "ellipsis") {
        if piece.id != pieces.first?.id {
          Button(.articleUp, systemImage: "arrow.up") { move(piece.id, by: -1) }
        }
        if piece.id != pieces.last?.id {
          Button(.articleDown, systemImage: "arrow.down") { move(piece.id, by: 1) }
        }
        Button(.actionDelete, systemImage: "trash", role: .destructive) {
          change { $0.removeAll { $0.id == piece.id } }
        }
      }
      .labelStyle(.iconOnly).foregroundStyle(.secondary).frame(width: 44, height: 44)
    }
  }
  @ViewBuilder private func shown(_ piece: Article.Piece) -> some View {
    switch piece.what {
    case .heading(let words):
      field(.articleHeading, words, piece.id) { .heading($0) }
        .font(.headline).accessibilityAddTraits(.isHeader)
    case .words(let words):
      field(.articleText, words, piece.id) { .words($0) }
        .font(.subheadline).lineSpacing(7)
    case .picture(let name):
      if let picture = bag.picture(named: name, wide: true) {
        Image(uiImage: picture).resizable().scaledToFit()
          .clipShape(.rect(cornerRadius: 12)).accessibilityLabel(.articlePicture)
      } else {
        Label(.articleGone, systemImage: "photo").foregroundStyle(.secondary).frame(minHeight: 44)
      }
    case .card(let id):
      if let card = Behind(id) {
        let label = Label(card.title ?? "", systemImage: card.symbol)
          .font(.subheadline.weight(.semibold)).frame(minHeight: 44)
        if case .kept(let other) = card, other.id != item.id {
          Button {
            opened = other
          } label: {
            label.contentShape(.rect)
          }.buttonStyle(.plain)
        } else {
          label
        }
      } else {
        Label(.articleGone, systemImage: "questionmark.square.dashed")
          .foregroundStyle(.secondary).frame(minHeight: 44)
      }
    case .unknown: EmptyView()
    }
  }
  private func field(
    _ title: LocalizedStringResource, _ words: String, _ id: Article.Piece.ID,
    _ make: @escaping (String) -> Article.Piece.What
  ) -> some View {
    TextField(
      title,
      text: Binding {
        words
      } set: { new in
        guard new != words else { return }
        change { pieces in
          if let index = pieces.firstIndex(where: { $0.id == id }) {
            pieces[index].what = make(new)
          }
        }
      }, axis: .vertical
    )
    .focused($writing, equals: id).frame(minHeight: 44)
  }

  private func change(_ make: (inout [Article.Piece]) -> Void) {
    var article = articles.article(on: item.id)
    let old = article
    make(&article.pieces)
    guard article != old else { return }
    if articles.write([(item.id, article)]) == nil {
      bag.trouble = String(localized: .articleNotSaved)
    }
  }
  private func add(_ what: Article.Piece.What) {
    let piece = Article.Piece(what)
    change { $0.append(piece) }
    writing = piece.id
  }
  private func move(_ id: Article.Piece.ID, by step: Int) {
    change { pieces in
      guard let index = pieces.firstIndex(where: { $0.id == id }),
        pieces.indices.contains(index + step)
      else { return }
      pieces.swapAt(index, index + step)
    }
  }
  private func clear(_ ids: [Article.Piece.ID]) {
    change { $0.removeAll { ids.contains($0.id) && $0.isBlank } }
  }
  private func take(_ new: PhotosPickerItem) async {
    guard let data = try? await new.loadTransferable(type: Data.self),
      let name = try? bag.lay(data)
    else {
      bag.trouble = String(localized: .askPictureFailed); return
    }
    change { $0.append(.init(.picture(name))) }
  }
}
