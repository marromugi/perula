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
  @Test func memosComeNewestFirstAndBeforeWhatWasInAnArticle() throws {
    let day = Date(timeIntervalSince1970: 1_790_000_000.1234)
    var cupboard = try cupboard()
    let old = Article([
      .init(id: "a", .heading("一")), .init(id: "p", .picture("p")), .init(id: "b", .words("二")),
    ])
    _ = try cupboard.apply(old.edits(on: card(cupboard)))
    for (index, words) in ["三", "四"].enumerated() {
      var article = try Article(on: card(cupboard))
      article.pieces.append(
        .init(id: words, at: day.addingTimeInterval(Double(index)), .words(words)))
      _ = try cupboard.apply(article.edits(on: card(cupboard)))
      #expect(try Article(on: card(cupboard)) == article)
    }
    var article = try Article(on: card(cupboard))
    #expect(article.memos.map(\.words) == ["四", "三", "一", "二"])
    #expect(article.memos.map { $0.at == nil } == [false, false, true, true])
    // Put right, it stays where it is.
    article.pieces[3] = article.pieces[3].saying("五")
    _ = try cupboard.apply(article.edits(on: card(cupboard)))
    #expect(try Article(on: card(cupboard)).memos.map(\.words) == ["四", "五", "一", "二"])
    #expect(try Article(on: card(cupboard)).pieces.prefix(3) == old.pieces.prefix(3))
  }
  @Test func aScriptAddsMemosAndLeavesThoseOfTheOther() throws {
    let day = Date(timeIntervalSince1970: 1_790_000_000)
    var cupboard = try cupboard()
    let old = Article([
      .init(id: "a", at: day, .words("相手の")), .init(id: "b", at: day + 1, .words("二")),
    ])
    _ = try cupboard.apply(old.edits(on: card(cupboard)))
    let writing = CardEdits.Writing(
      id: note.id.uuidString,
      body: [.init(id: "b", text: "直した"), .init(text: "三"), .init(text: "四")])
    let new = try writing.article(on: card(cupboard), at: day + 9) { $0 == "a" }
    _ = try cupboard.apply(new.edits(on: card(cupboard)))
    let memos = try Article(on: card(cupboard)).memos
    #expect(memos.map(\.words) == ["四", "三", "直した", "相手の"])
    #expect(memos.last == old.pieces[0] && memos[2].at == day + 1)
  }
  @Test func isToldWithTheCardItIsOn() throws {
    var cupboard = try cupboard()
    let article = Article([
      .init(id: "a", .heading("一日目")), .init(id: "p", .picture("a.jpg")),
      .init(id: "c", .card(other.id.uuidString)),
      .init(id: "m", at: .init(timeIntervalSince1970: 1_790_000_000), .words("晴れ")),
    ])
    _ = try cupboard.apply(article.edits(on: card(cupboard)))
    let carried = Carried(
      [note], ProjectsFile(projects: [trip]), NotebooksFile(), [], [], me: "a")
    var telling = Telling(carried, [], permits: Permits { _ in true })
    telling.tell(articlesIn: cupboard.contents) { $1 == "m" }
    let at = KeptItem.moment(.init(timeIntervalSince1970: 1_790_000_000), in: .current)
    let told = telling.cards.first { $0.id == note.id.uuidString }?.fields["記事"]
    #expect(
      told
        == .list([
          .parts(["id": .words("a"), "見出し": .words("一日目")]),
          .parts(["id": .words("p"), "写真": .flag(true)]), .parts(["id": .words("c")]),
          .parts([
            "id": .words("m"), "文章": .words("晴れ"), "書いた時": .words(at), "相手が書いた": .flag(true),
          ]),
        ]))
    var none = Telling(carried, [], permits: Permits { _ in false })
    none.tell(articlesIn: cupboard.contents)
    #expect(none.cards.isEmpty)
  }
}
