import Foundation
import Testing
import Together

@testable import Cards
@testable import Kept

/// One iPhone's side of a shared project, doing what `App/Sharing.swift` does.
private struct Side {
  let project: Project
  var item: KeptItem?
  var book = Book(me: "me")
  var space: SharedProject
  let id: UUID

  init(_ project: Project, _ id: UUID, isHosted: Bool, isViewing: Bool? = nil) {
    (self.project, self.id) = (project, id)
    space = SharedProject(
      id: "s", companion: "other", project: project.id, isMade: true, isHosted: isHosted,
      isViewing: isViewing)
    book.set(id.uuidString, [.name: .text("ホール")])
  }
  var card: Card { book.withMemos(id.uuidString) ?? Card(id: id.uuidString, values: [:]) }
  var article: [Article.Piece.What] { Article(on: card).pieces.map(\.what) }
  var own: OwnWords { OwnWords(item ?? KeptItem(id: id), on: card) }

  mutating func write(_ pieces: [Article.Piece]) { apply(Article(pieces).edits(on: card)) }
  mutating func apply(_ edits: [CardEdit]) {
    for edit in edits {
      switch edit {
      case .set(let id, let values): book.set(id, values)
      case .add(let id, _, let values): book.set(id, values.mapValues(Optional.some))
      case .remove(let id, _): book.remove(id)
      case .removeRow(let id, let label, let row):
        book.set(id, CardTable.removing(row, under: label, on: card))
      default: Issue.record("Not expected")
      }
    }
  }
  mutating func tell(isForAgent: Bool = false) -> [Change] {
    let card = card
    Outgoing(
      project, item.map { [$0] } ?? [], [], to: space, isForAgent: isForAgent, nameless: "写真"
    ) { OwnWords($0, on: card) }.tell(&space, others: [])
    defer { space.outbox = [] }
    return space.outbox.map(\.change)
  }
  mutating func hear(_ changes: [Change]) {
    space.beginWriters()
    for change in changes { _ = space.take(change) }
    space.noteWriters(on: id, here: Set(Article(on: card).pieces.map(\.id)))
    let name = "item:\(id)"
    guard space.replica.items[name] != nil else { return }
    var new = item ?? KeptItem(id: id, state: .found)
    new.become(
      space.replica.fields(name), in: project.id, nameless: "写真",
      own: space.ownFacts(of: id, on: item)
    ) { space.replica.items[name]?[$0]?.stamp.by != space.replica.me }
    item = new
    apply(space.articleEdits(on: card) { $0 == id.uuidString })
  }
}

struct OwnWordsTests {
  private let project = Project(name: "春の会")
  private let id = UUID()
  private func sides() -> (Side, Side) {
    var a = Side(project, id, isHosted: true)
    a.item = KeptItem(id: id, state: .found, filed: .init(project: project.id, kind: "式場"))
    return (a, Side(project, id, isHosted: false))
  }
  private func even(_ a: inout Side, _ b: inout Side) {
    for _ in 0..<3 {
      let (from, back) = (a.tell(), b.tell())
      b.hear(from)
      a.hear(back)
    }
  }

  @Test func bothHaveTheFactsAndTheArticle() {
    var (a, b) = sides()
    a.item?.filed?.set("評価", "4", .said)
    a.write([.init(id: "1", .heading("庭")), .init(id: "2", .words("広い|静か"))])
    even(&a, &b)
    #expect(b.item?.filed?.text("評価") == "4")
    #expect(b.item?.filed?.facts.first { $0.name == "評価" }?.source == .theirs)
    #expect(b.article == [.heading("庭"), .words("広い|静か")])
    // Each changes a part of it.
    b.item?.filed?.set("評価", "5", .said)
    b.write([.init(id: "1", .heading("庭")), .init(id: "2", .words("広い"))])
    a.write([.init(id: "1", .heading("中庭")), .init(id: "2", .words("広い|静か"))])
    even(&a, &b)
    #expect(a.item?.filed?.text("評価") == "5" && b.item?.filed?.text("評価") == "5")
    #expect(a.article == [.heading("中庭"), .words("広い")] && a.article == b.article)
    // And takes a part of it off.
    b.item?.filed?.set("評価", nil, .said)
    a.write([.init(id: "2", .words("広い"))])
    even(&a, &b)
    #expect(a.item?.filed?.text("評価") == nil && b.article == [.words("広い")])
    #expect(a.tell().isEmpty && b.tell().isEmpty)
  }

  @Test func aMemoTellsWhenItWasWrittenAndByWhom() {
    var (a, b) = sides()
    let day = Date(timeIntervalSince1970: 1_790_000_000)
    a.item?.note = "ひとこと"
    a.write([.init(id: "1", at: day, .words("広い"))])
    even(&a, &b)
    b.write(Article(on: b.card).pieces + [.init(id: "2", at: day + 60, .words("静か"))])
    even(&a, &b)
    for side in [a, b] {
      #expect(Article(on: side.card).memos.map(\.words) == ["静か", "広い"])
      #expect(Article(on: side.card).memos.map(\.at) == [day + 60, day])
    }
    #expect(a.space.isTheirs("2") && !a.space.isTheirs("1"))
    #expect(b.space.isTheirs("1") && !b.space.isTheirs("2"))
    #expect(b.space.isTheirNote("ひとこと", on: id) && !a.space.isTheirNote("ひとこと", on: id))
    #expect(!b.space.isTheirNote("別", on: id))
    #expect(a.space.memo(in: ["name", "piece.2"], on: id) == "静か")
    b.write(Article(on: b.card).pieces.filter { $0.id != "2" })
    even(&a, &b)
    #expect(a.article == [.words("広い")] && a.space.memo(in: ["piece.2"], on: id) == nil)
    b.space.isEnded = true
    #expect(!b.space.isTheirNote("ひとこと", on: id))
  }
  @Test(arguments: [true, false])
  func anOlderVersionOfTheOtherChangesNeitherTimesNorWriters(isSharedBefore: Bool) throws {
    var (a, b) = sides()
    let day = Date(timeIntervalSince1970: 1_790_000_000)
    a.write([.init(id: "1", at: day, .words("広い"))])
    even(&a, &b)
    b.write(Article(on: b.card).pieces + [.init(id: "2", at: day + 60, .words("静か"))])
    even(&a, &b)
    if isSharedBefore { a.space.theirMemos = nil }
    // It numbers all of them from the top when it adds one.
    let change = b.space.replica.set(
      "item:\(id)", ["piece.1": "0|text|広い", "piece.2": "1|text|静か", "piece.3": "2|text|古い版"])
    for (index, words) in ["広い", "静か", "古い版"].enumerated() {
      let row = CardTable.Row(
        id: "\(index + 1)", order: Decimal(index), cells: [AppLabel.text.id: ["": .text(words)]])
      b.book.set(id.uuidString, CardTable.written(row, under: AppLabel.body.id))
    }
    a.hear([try #require(change)])
    #expect(Article(on: a.card).pieces.map(\.at) == [nil, day, day + 60])
    #expect(!a.space.isTheirs("1") && a.space.isTheirs("2") && a.space.isTheirs("3"))
    even(&a, &b)
    #expect(Article(on: b.card).memos.map(\.at) == [day + 60, day, nil])
    #expect(a.space.isTheirs("2") && !b.space.isTheirs("2") && b.space.isTheirs("1"))
    #expect(a.tell().isEmpty && b.tell().isEmpty)
  }
  @Test func aMemoStaysItsWritersWhenTheyShareAnew() {
    var (a, b) = sides()
    even(&a, &b)
    b.write([.init(id: "2", at: .now, .words("静か"))])
    even(&a, &b)
    let before = a.space
    a.space = SharedProject(
      id: "t", companion: "other", project: project.id, isMade: true, isHosted: true)
    b.space = SharedProject(
      id: "t", companion: "other", project: project.id, isMade: true, isHosted: false)
    even(&a, &b)
    #expect(!b.space.isTheirs("2") && before.isTheirs("2"))
  }
  @Test func aPieceInAnotherPlaceIsNotAnotherPiece() {
    #expect(OwnWords.isMoved("piece.1", from: "0|text|a", to: "3|text|a"))
    #expect(!OwnWords.isMoved("piece.1", from: "0|text|a", to: "0|text|b"))
    #expect(!OwnWords.isMoved("piece.1", from: nil, to: "0|text|b"))
    #expect(!OwnWords.isMoved("note", from: "a", to: "a"))
  }
  @Test func addingAMemoTellsNothingOfTheRest() {
    var (a, b) = sides()
    a.write([.init(id: "1", .heading("庭")), .init(id: "2", .words("広い"))])
    even(&a, &b)
    b.write([.init(id: "2", .words("広い"))])
    even(&a, &b)
    a.write(Article(on: a.card).pieces + [.init(id: "3", at: .now, .words("静か"))])
    #expect(a.tell().flatMap(\.fields.keys) == ["piece.3"])
  }
  @Test func whatWasThereBeforeIsHeldBackUntilItIsWrittenAnewOrShown() {
    var (a, b) = sides()
    a.item?.filed?.set("評価", "4", .said)
    a.item?.filed?.set("予約", "未定", .said)
    a.write([.init(id: "1", .words("前から")), .init(id: "2", .words("これも"))])
    a.space.heldBack = nil
    // Nothing of it goes out before it was made out what is old.
    even(&a, &b)
    #expect(b.article.isEmpty && b.item?.filed?.facts.isEmpty == true)
    a.space.holdBack([id: a.own])
    a.write([
      .init(id: "1", .words("前から")), .init(id: "2", .words("これも")), .init(id: "3", .words("新しい")),
    ])
    a.item?.filed?.set("評価", "5", .said)
    even(&a, &b)
    #expect(b.article == [.words("新しい")])
    #expect(b.item?.filed?.facts.map(\.name) == ["評価"])
    #expect(a.article.count == 3 && a.item?.filed?.text("予約") == "未定")
    #expect(a.space.holdsBack(id, a.own))
    // What was written anew stays told, also when it is as it was again.
    a.item?.filed?.set("評価", "4", .said)
    even(&a, &b)
    #expect(b.item?.filed?.text("評価") == "4")
    a.space.showHeldBack(id)
    even(&a, &b)
    #expect(b.article == [.words("前から"), .words("これも"), .words("新しい")])
    #expect(b.item?.filed?.text("予約") == "未定" && !a.space.holdsBack(id, a.own))
  }

  @Test func whatIsHeldBackIsNotWrittenOver() {
    var (a, b) = sides()
    a.item?.filed?.set("評価", "4", .said)
    a.space.heldBack = nil
    a.space.holdBack([id: a.own])
    even(&a, &b)
    b.item?.filed?.set("評価", "1", .said)
    even(&a, &b)
    #expect(a.item?.filed?.text("評価") == "4" && b.item?.filed?.text("評価") == "1")
  }

  @Test func neitherAgentsNorThoseWhoOnlySeeItAreTold() {
    for (isForAgent, isViewing) in [(true, nil), (false, true)] as [(Bool, Bool?)] {
      var a = Side(project, id, isHosted: true, isViewing: isViewing)
      a.item = KeptItem(id: id, state: .found, filed: .init(project: project.id, kind: "式場"))
      a.item?.filed?.set("評価", "4", .said)
      a.write([.init(id: "1", .words("ひみつ"))])
      let told = a.tell(isForAgent: isForAgent).flatMap(\.fields.keys)
      #expect(!told.isEmpty && !told.contains { OwnWords.has($0) })
    }
  }

  @Test func picturesAndCardsTheOtherCannotKnowOfAreNotTold() {
    var (a, b) = sides()
    a.write([
      .init(id: "1", .words("文")), .init(id: "2", .picture("a.jpg")),
      .init(id: "3", .card(UUID().uuidString)), .init(id: "4", .card(id.uuidString)),
    ])
    even(&a, &b)
    #expect(b.article == [.words("文"), .card(id.uuidString)])
    #expect(a.article.count == 4)
  }

  @Test func whatThisVersionCannotReadOrPutDownIsNotTakenFromTheOther() throws {
    var (a, b) = sides()
    even(&a, &b)
    var there = Replica(me: "newer")
    for _ in 0..<9 { _ = there.set("clock", ["x": UUID().uuidString]) }
    let change = there.set(
      "item:\(id)",
      ["piece.1": "0|table|x", "piece.2": "1|card|elsewhere", "piece.3": "2|text|a"]
    )
    a.hear([try #require(change)])
    #expect(a.article == [.words("a")] && a.tell().isEmpty)
    // While the cards can't be read, the article is not told as taken off.
    let item = try #require(a.item)
    Outgoing(project, [item], [], to: a.space, isForAgent: false, nameless: "写真") {
      OwnWords($0, on: nil)
    }.tell(&a.space, others: [])
    #expect(a.space.outbox.isEmpty)
  }
}
