import Assistant
import Cards
import Foundation
import Testing
import Vault

@testable import Kept

struct ReworkTests {
  private let trip = Project(name: "旅行"), day = "2027-01-05"
  private let what = Field(name: "店", type: .place), total = Field(name: "金額", type: .money),
    on = Field(name: "日付", type: .moment), who = Field(name: "誰", type: .person)
  private var book: Notebook
  private var entry: Entry
  private var soba: KeptItem
  init() {
    book = Notebook(name: "家計簿", isMoney: true, fields: [what, total, on, who])
    entry = Entry(
      notebook: book.id,
      values: [
        what.id: .init(text: "見本の店", source: .written),
        total.id: .init(text: "1200 JPY", source: .written),
      ], split: [.init(name: "A", amount: 600), .init(name: "B", amount: 600)])
    soba = KeptItem(shops: [.init(name: "見本", isSure: true)])
    soba.filed = Filed(project: trip.id, kind: "店")
    soba.state = .settled
  }
  private func cupboard() throws -> Cupboard {
    let files = KeptFiles(
      items: [soba], projects: ProjectsFile(projects: [trip]),
      notebooks: NotebooksFile(books: [book], entries: [entry]))
    let group = { (_: KeptItem, _: [String: String]) in "そのほか" }
    return try Cupboard(files.moved { group($0, [:]) }, group: group)
  }
  private func edits(_ json: String...) throws -> CardEdits {
    var edits = CardEdits()
    edits.take(
      try json.map { try JSONDecoder().decode(CardEdits.Edit.self, from: Data($0.utf8)) })
    return edits
  }
  private func working(_ edits: CardEdits, _ on: Cupboard) -> Reworking {
    Reworking(edits, on.files, on.contents)
  }

  private func rows(_ work: Reworking) -> [Block.Changes.Row] { work.rows { $0.name ?? "" } }

  @Test func changesAPocketAndPutsItBack() throws {
    var cupboard = try cupboard()
    let before = cupboard.files
    let edits = try edits(
      #"{"does":"change","kind":"ノート","id":"\#(trip.id)","name":"金沢","date":"\#(day)","away":true}"#,
      #"{"does":"change","kind":"ノート","id":"\#(book.id)","name":"財布"}"#)
    let work = working(edits, cupboard)
    #expect(rows(work).map(\.what) == ["名前", "日付", "しまった", "名前"])
    let done = try cupboard.apply(work.edits()).done
    let now = try #require(cupboard.files.projects.projects.first)
    #expect(now.name == "金沢" && now.isPutAway && now.day.map(KeptItem.written) == day)
    #expect(cupboard.files.notebooks.books.map(\.name) == ["財布"])
    #expect(rows(working(edits, cupboard)).isEmpty)

    // Taken away again, and the pocket has no day.
    let none = try self.edits(
      #"{"does":"change","kind":"ノート","id":"\#(trip.id)","date":null}"#)
    var other = cupboard
    _ = try other.apply(working(none, other).edits())
    #expect(other.files.projects.projects.first?.day == nil)

    _ = try cupboard.undo(done)
    #expect(cupboard.files.different(from: before) == [])
  }
  @Test func changesARecordAndPutsItBack() throws {
    var cupboard = try cupboard()
    let before = cupboard.files
    let edits = try edits(
      #"{"does":"change","kind":"記録","id":"\#(entry.id)","fields":{"金額":{"額":1500,"通貨":"JPY"},"日付":"2027-01-05T12:30","誰":"C","店":null}}"#
    )
    let work = working(edits, cupboard)
    #expect(rows(work).map(\.what) == ["店", "金額", "日付", "誰"])
    let done = try cupboard.apply(work.edits()).done
    let now = try #require(cupboard.files.notebooks.entries.first)
    #expect(
      now.values == [
        total.id: .init(text: "1500 JPY", source: .said),
        on.id: .init(text: "2027-01-05T12:30", source: .said),
        who.id: .init(text: "C", source: .said),
      ])
    // It was of another total.
    #expect(now.split == nil)
    _ = try cupboard.undo(done)
    #expect(cupboard.files.different(from: before) == [])
  }
  @Test func addsARecordAndAPocket() throws {
    var cupboard = try cupboard()
    let before = cupboard.files
    let edits = try edits(
      #"{"does":"add","kind":"ノート","id":"added 9","name":"引っ越し","date":"\#(day)"}"#,
      #"{"does":"add","kind":"記録","id":"added 10","in":"\#(book.id)","fields":{"店":"別の店","金額":{"額":80,"通貨":"JPY"}}}"#,
      #"{"does":"add","kind":"もの","id":"added 11","name":"灯り","in":"added 9","fields":{"費用":4}}"#
    )
    let work = working(edits, cupboard)
    #expect(rows(work).map(\.what) == ["ポケットを作る", "日付", "記録を足す", "店", "金額"])
    let done = try cupboard.apply(work.edits()).done
    let pocket = try #require(edits.made["added 9"])
    #expect(work.made(pocket)?.name == "引っ越し")
    #expect(cupboard.files.projects.projects.map(\.name) == ["旅行", "引っ越し"])
    #expect(cupboard.files.projects.projects.last?.day.map(KeptItem.written) == day)
    #expect(cupboard.files.notebooks.entries.map { $0.name(book) } == ["見本の店", "別の店"])

    let thing = try #require(edits.things.first)
    let item = KeptItem(thing, id: UUID())
    #expect(item.filed?.project == pocket && item.name == "灯り" && item.state == .settled)
    #expect(item.filed?.kind == Filed.other)

    _ = try cupboard.undo(done)
    #expect(cupboard.files.different(from: before) == [])
  }
  @Test func takesAwayOnlyWithAWordAndPutsItBack() throws {
    var cupboard = try cupboard()
    let before = cupboard.files
    let edits = try edits(
      #"{"does":"remove","kind":"もの","id":"\#(soba.id)"}"#,
      #"{"does":"remove","kind":"記録","id":"\#(entry.id)"}"#)
    #expect(edits.needsWord(seenIn: []) { _ in false })
    let work = working(edits, cupboard)
    #expect(rows(work).map(\.what) == ["ものを消す", "記録を消す"])
    let done = try cupboard.apply(work.edits()).done
    #expect(cupboard.files.items.isEmpty && cupboard.files.notebooks.entries.isEmpty)
    #expect(cupboard.left.gone[.reading] == [soba.id.uuidString])
    #expect(rows(working(edits, cupboard)).isEmpty)
    _ = try cupboard.undo(done)
    #expect(cupboard.files.different(from: before) == [])
  }
  @Test func whatIsOfAnotherKindIsRefusedAndNothingIsDone() throws {
    var cupboard = try cupboard()
    let before = cupboard.files
    let edits = try edits(
      #"{"does":"change","kind":"ノート","id":"\#(trip.id)","name":"金沢"}"#,
      #"{"does":"change","kind":"記録","id":"\#(entry.id)","fields":{"金額":"たくさん"}}"#)
    let all = working(edits, cupboard).edits()
    #expect(throws: Cabinet.Refusal.self) { _ = try cupboard.apply(all) }
    #expect(cupboard.files.different(from: before) == [])
  }
  @Test func aThingToDoIsDoneAndPutBack() throws {
    let old = Arrival(title: "電話", cue: .undecided)
    let done = CardEdits.Arrangement(id: old.id.uuidString, isDone: true)
    #expect(old.rows(done) { _ in nil }.map(\.what) == ["済み"])
    var wrote = old
    wrote.take(done)
    #expect(wrote.answer == .yes && wrote.answered != nil)
    var back = wrote
    back.giveBack(done, from: old, wrote: wrote)
    #expect(back == old)
  }
  @Test(arguments: [
    #"{"does":"change","kind":"ノート","id":"A","date":"2027-02-30"}"#,
    #"{"does":"change","kind":"ノート","id":"A","date":"2027-01-05T10:00"}"#,
    #"{"does":"add","kind":"記録","id":"n","fields":{}}"#,
    #"{"does":"add","kind":"もの","id":"n"}"#, #"{"does":"remove","kind":"ノート","id":"A"}"#,
  ])
  func refusesWhatCantBe(_ json: String) {
    #expect(throws: DecodingError.self) { try edits(json) }
  }
}
