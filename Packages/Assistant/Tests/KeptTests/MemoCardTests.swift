import Cards
import Foundation
import Testing
import Vault

@testable import Kept

/// Each memo is a card of its own, which is seen nowhere but on its thing.
struct MemoCardTests {
  private let day = Date(timeIntervalSince1970: 1_790_000_000)
  private let item = KeptItem(text: "見本"), other = KeptItem(text: "別の物")
  private static func group(_ item: KeptItem, _ called: [String: String]) -> String { "そのほか" }
  private func cupboard() throws -> Cupboard {
    try Cupboard(
      KeptFiles(items: [item, other]).moved { Self.group($0, [:]) }, group: Self.group)
  }
  private func card(_ cupboard: Cupboard) throws -> Card {
    try #require(cupboard.contents.book.withMemos(item.id.uuidString))
  }
  private func memos(_ cupboard: Cupboard) -> [Card] {
    cupboard.contents.book.reading().cards.values.filter { $0[OwnSlot.was] == Was.memo.value }
  }
  private var article: Article {
    Article([
      .init(id: "h", .heading("題")), .init(id: "p", .picture("p")),
      .init(id: "a", at: day, .words("一")), .init(id: "b", at: day + 1, .words("二")),
    ])
  }
  /// As the version before wrote it, all of it in rows.
  private func rows(_ contents: Vault.Contents) -> Vault.Contents {
    var contents = contents
    for (index, piece) in article.pieces.enumerated() {
      guard let (column, value) = Article.cell(piece.what) else { continue }
      let row = CardTable.Row(
        id: piece.id, order: piece.at.map(Article.Piece.place) ?? Decimal(index),
        cells: [column.id: ["": value]])
      contents.book.set(item.id.uuidString, CardTable.written(row, under: AppLabel.body.id))
    }
    return contents
  }

  @Test func isACardAndInNoFile() throws {
    var cupboard = try cupboard()
    let before = cupboard.files
    _ = try cupboard.apply(article.edits(on: card(cupboard)))
    #expect(Set(memos(cupboard).map { $0[AppLabel.text.slot] }) == [.text("一"), .text("二")])
    #expect(try Article(on: card(cupboard)) == article)
    #expect(try KeptFiles(cupboard.contents).different(from: before) == [])
    #expect(try cupboard.partMemos() == nil)
  }
  @Test func thatWasTakenOffCanComeBack() throws {
    var cupboard = try cupboard()
    _ = try cupboard.apply(article.edits(on: card(cupboard)))
    var less = article
    less.pieces.removeLast()
    _ = try cupboard.apply(less.edits(on: card(cupboard)))
    #expect(try memos(cupboard).count == 1 && Article(on: card(cupboard)) == less)
    // As when someone else went on with it.
    less.pieces.append(.init(id: "b", at: day + 2, .heading("三")))
    let done = try cupboard.apply(less.edits(on: card(cupboard))).done
    #expect(try memos(cupboard).count == 2 && Article(on: card(cupboard)) == less)
    _ = try cupboard.undo(done)
    #expect(memos(cupboard).count == 1)
  }
  @Test(arguments: [true, false]) func goesWithItsThing(isAsked: Bool) throws {
    var cupboard = try cupboard()
    _ = try cupboard.apply(article.edits(on: card(cupboard)))
    guard isAsked else {
      var files = cupboard.files
      files.items.removeAll { $0.id == item.id }
      let changes = try cupboard.change(to: files)
      #expect(memos(cupboard).isEmpty)
      #expect(changes.cards.count { $0.item.contains("/") } == 2)
      return
    }
    let id = item.id.uuidString
    let others = Others(of: [id], cupboard.files, cupboard.contents) { $0.name ?? "" }
    let edits = others.removal(of: [id], withOthers: false, cupboard.files, cupboard.contents)
    let done = try cupboard.apply(edits).done
    #expect(memos(cupboard).isEmpty)
    _ = try cupboard.undo(done)
    #expect(try Article(on: card(cupboard)) == article)
  }
  /// Someone else gives a piece its id, which may be that of a card here.
  @Test func anIdFromElsewhereWritesOverNoOtherCard() throws {
    var cupboard = try cupboard()
    let new = Article([.init(id: other.id.uuidString, at: day, .words("一"))])
    _ = try cupboard.apply(new.edits(on: card(cupboard)))
    #expect(cupboard.files.items.map(\.text) == ["見本", "別の物"])
    #expect(try Article(on: card(cupboard)) == new)
  }

  @Test func theRowsBecomeCardsOnce() throws {
    let contents = rows(try cupboard().contents)
    var cupboard = try Cupboard(contents, group: Self.group)
    #expect(try memos(cupboard).isEmpty && Article(on: card(cupboard)) == article)
    _ = try #require(try cupboard.partMemos())
    #expect(try memos(cupboard).count == 2 && Article(on: card(cupboard)) == article)
    let own = try #require(cupboard.contents.book.own(item.id.uuidString))
    #expect(own.table(AppLabel.body.id).rows.map(\.id) == ["h", "p"])
    #expect(cupboard.contents.articles == contents.articles)
    #expect(try cupboard.partMemos() == nil)
  }
  /// What the others are told is the same before and after, so an older version of theirs takes nothing for new or gone.
  @Test func othersHearNothingOfIt() throws {
    var cupboard = try Cupboard(rows(try cupboard().contents), group: Self.group)
    let before = try OwnWords(item, on: card(cupboard))
    _ = try cupboard.partMemos()
    #expect(try OwnWords(item, on: card(cupboard)) == before && before.words.count == 3)
  }
  @Test func theDatabaseIsCopiedFirst() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    let cards = folder.appending(path: "cards"), copy = cards.appending(path: "unparted.sqlite")
    try FileManager.default.createDirectory(at: cards, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let contents = rows(try cupboard().contents)
    try Vault(at: cards.appending(path: "kept.sqlite")).replace(with: contents)
    for _ in 0..<2 {
      guard case .ready(let keeper) = Keeper.open(in: folder, group: Self.group) else {
        Issue.record("Not ready")
        return
      }
      #expect(keeper.trouble == nil && keeper.contents.articles == contents.articles)
      #expect(keeper.contents.book.memos(on: item.id.uuidString).count == 2)
    }
    let old = try #require(try Vault(at: copy).contents())
    #expect(old.articles == contents.articles && old.book.memos(on: item.id.uuidString).isEmpty)
    _ = Keeper.open(in: folder, now: .now + 31 * 86400, group: Self.group)
    #expect(!FileManager.default.fileExists(atPath: copy.path))
  }
}
