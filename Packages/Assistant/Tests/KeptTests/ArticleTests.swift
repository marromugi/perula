import Assistant
import Cards
import Foundation
import Testing
import Vault

@testable import Kept

struct ArticleTests {
  private let trip = Project(name: "旅行")
  private var note: KeptItem
  private let other = KeptItem(text: "別の物")
  init() {
    note = KeptItem(text: "見本")
    note.filed = Filed(project: trip.id, kind: Filed.memo)
    note.state = .settled
  }
  private func cupboard() throws -> Cupboard {
    let files = KeptFiles(items: [note, other], projects: ProjectsFile(projects: [trip]))
    let group = { (_: KeptItem, _: [String: String]) in "そのほか" }
    return try Cupboard(files.moved { group($0, [:]) }, group: group)
  }
  private func card(_ cupboard: Cupboard) throws -> Card {
    try #require(cupboard.contents.book.own(note.id.uuidString))
  }

  @Test func isWrittenPutRightAndPutBack() throws {
    var cupboard = try cupboard()
    let before = cupboard.files
    var article = Article([
      .init(.heading("一日目")), .init(.words("晴れ")), .init(.picture("a.jpg")),
      .init(.card(other.id.uuidString)),
    ])
    _ = try cupboard.apply(article.edits(on: card(cupboard)))
    #expect(try Article(on: card(cupboard)) == article)
    #expect(try article.edits(on: card(cupboard)).isEmpty)

    // One is put right, one taken out, one put in, and two change places.
    let first = article
    article.pieces[1].what = .heading("二日目")
    article.pieces.remove(at: 2)
    article.pieces.insert(.init(.words("雨")), at: 0)
    article.pieces.swapAt(1, 2)
    let done = try cupboard.apply(article.edits(on: card(cupboard))).done
    #expect(try Article(on: card(cupboard)) == article)
    _ = try cupboard.undo(done)
    #expect(try Article(on: card(cupboard)) == first)
    // The files know nothing of it, and it stays when they change.
    #expect(cupboard.files.different(from: before) == [])
    var files = cupboard.files
    files.items[0].note = "高い"
    files.items[0].filed = nil
    files.projects.projects = []
    _ = try cupboard.change(to: files)
    #expect(try Article(on: card(cupboard)) == first)
    // One that it shows goes away, and the rest can still be put right.
    files.items.removeAll { $0.id == other.id }
    _ = try cupboard.change(to: files)
    var last = first
    last.pieces[0].what = .heading("")
    _ = try cupboard.apply(last.edits(on: card(cupboard)))
    #expect(try Article(on: card(cupboard)) == last)
  }
  @Test func aScriptNamesWhatStays() throws {
    let old = Article([
      .init(id: "a", .heading("一")), .init(id: "b", .words("二")), .init(id: "c", .picture("p")),
    ])
    var cupboard = try cupboard()
    _ = try cupboard.apply(old.edits(on: card(cupboard)))
    let json =
      #"{"does":"write","id":"\#(note.id)","body":[{"id":"c"},{"id":"b","text":"三"},{"id":"gone"},{"heading":"四"}]}"#
    guard
      case .write(let writing) = try JSONDecoder().decode(
        CardEdits.Edit.self, from: Data(json.utf8))
    else { Issue.record("Not read"); return }
    let now = try writing.article(on: card(cupboard)).pieces
    #expect(now.map(\.what) == [.picture("p"), .words("三"), .heading("四")])
    #expect(now.prefix(2).map(\.id) == ["c", "b"])
  }
  @Test func isToldWithTheCardItIsOn() throws {
    var cupboard = try cupboard()
    let article = Article([
      .init(id: "a", .heading("一日目")), .init(id: "p", .picture("a.jpg")),
      .init(id: "c", .card(other.id.uuidString)),
    ])
    _ = try cupboard.apply(article.edits(on: card(cupboard)))
    let carried = Carried(
      [note], ProjectsFile(projects: [trip]), NotebooksFile(), [], [], me: "a")
    var telling = Telling(carried, [], permits: Permits { _ in true })
    telling.tell(articlesIn: cupboard.contents)
    let told = telling.cards.first { $0.id == note.id.uuidString }?.fields["記事"]
    #expect(
      told
        == .list([
          .parts(["id": .words("a"), "見出し": .words("一日目")]),
          .parts(["id": .words("p"), "写真": .flag(true)]), .parts(["id": .words("c")]),
        ]))
    var none = Telling(carried, [], permits: Permits { _ in false })
    none.tell(articlesIn: cupboard.contents)
    #expect(none.cards.isEmpty)
  }
}
