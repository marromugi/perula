import Assistant
import Cards
import Foundation
import Testing

@testable import Kept

struct CardEditsTests {
  private let trip = UUID(), wedding = UUID()
  private func name(_ id: UUID) -> String? { [trip: "金沢", wedding: "結婚式"][id] }
  private var soba: KeptItem {
    KeptItem(
      note: "静か", state: .found,
      finding: .init(
        kind: .place, name: "そば処", summary: "手打ち", places: [], starts: nil, ends: nil,
        hours: "11:00-"),
      filed: Filed(
        project: trip, kind: "店",
        facts: [
          Fact(name: Filed.cost, text: "900 JPY", source: .written),
          Fact(name: "席", text: "4", source: .said),
        ]))
  }
  private func read(_ json: String) throws -> CardEdits.Edit {
    try JSONDecoder().decode(CardEdits.Edit.self, from: Data(json.utf8))
  }
  private func edits(_ all: CardEdits.Change...) -> CardEdits {
    var edits = CardEdits()
    edits.take(all.map { .change($0) })
    return edits
  }

  @Test func readsWhatAScriptDid() throws {
    #expect(
      try read(
        #"{"does":"change","id":"A","name":"x","in":"N","fields":{"費用":{"額":1200,"通貨":"JPY"},"メモ":null}}"#
      )
        == .change(
          .init(
            id: "A", name: "x", home: .note("N"),
            fields: ["費用": .money(1200, "JPY"), "メモ": .nothing])))
    #expect(
      try read(#"{"does":"change","id":"A","in":null}"#) == .change(.init(id: "A", home: .outside)))
    #expect(
      try read(#"{"does":"change","id":"A","fields":{"席":4}}"#)
        == .change(.init(id: "A", fields: ["席": .number(4)])))
    #expect(
      try read(#"{"does":"add","id":"n","kind":"やること","name":"電話","in":"N","about":"A"}"#)
        == .add(.init(name: "電話", home: "N", about: "A")))
    let starts = try #require(KeptItem.day("2027-01-16T12:00")).date
    #expect(
      try read(#"{"does":"add","id":"n","kind":"予定","name":"そば","at":"2027-01-16T12:00"}"#)
        == .add(.init(name: "そば", starts: starts)))
  }
  @Test(arguments: [
    #"{"does":"burn","id":"A"}"#, #"{"does":"add","id":"n","kind":"予定","name":"x"}"#,
    #"{"does":"add","id":"n","kind":"予定","name":"x","at":"2027-01-16"}"#,
    #"{"does":"add","id":"n","kind":"やること","name":"x","at":"2027-01-16T12:00"}"#,
  ])
  func refusesWhatItDoesNotKnow(_ json: String) {
    #expect(throws: DecodingError.self) { try read(json) }
  }

  @Test func gathersWhatIsDoneToOneCard() {
    let gathered = edits(
      .init(id: "A", name: "一", fields: ["席": .number(4), "メモ": .words("m")]),
      .init(id: "B", home: .outside), .init(id: "A", name: "二", fields: ["席": .number(5)]))
    #expect(
      gathered.changes == [
        .init(id: "A", name: "二", fields: ["席": .number(5), "メモ": .words("m")]),
        .init(id: "B", home: .outside),
      ])
    #expect(!gathered.isEmpty && CardEdits().isEmpty)
  }
  @Test func leavesBehindWhatDoesNotGoWhereItGoes() {
    let start = CardEdits.Change(
      id: "A", fields: ["席": .number(4), "メモ": .words("m"), "棚": .words("s")])
    #expect(
      edits(start, .init(id: "A", home: .outside)).changes[0].fields
        == ["メモ": .words("m"), "棚": .words("s")])
    #expect(
      edits(start, .init(id: "A", home: .note("N"))).changes[0].fields
        == ["メモ": .words("m"), "席": .number(4)])
  }

  @Test func takesInWhatIsChanged() throws {
    var item = soba
    item.take(
      .init(
        id: "", name: "そば",
        fields: [
          "費用": .money(1200, "JPY"), "席": .nothing, "メモ": .words(" "), "分類": .words("昼"),
        ]))
    #expect(item.name == "そば" && item.finding?.summary == "手打ち" && item.finding?.hours == "11:00-")
    #expect(
      item.filed
        == Filed(
          project: trip, kind: "昼",
          facts: [Fact(name: Filed.cost, text: "1200 JPY", source: .said)]))
    #expect(item.note == nil && item.state == .found)
    item.take(.init(id: "", fields: ["分類": .nothing]))
    #expect(item.filed?.kind == Filed.other)
  }
  @Test func isNotReadAnewOnceThePersonNamedIt() {
    var item = KeptItem(link: URL(string: "https://example.com"))
    item.take(.init(id: "", fields: ["棚": .words("行きたい所")]))
    #expect(item.state == .waiting && item.shelf == "行きたい所")
    item.take(.init(id: "", name: "展"))
    #expect(item.state == .settled && item.name == "展")
  }
  @Test func namesAMemoByItsWords() {
    var item = KeptItem(text: "古い", filed: Filed(project: trip, kind: "店"))
    item.take(.init(id: "", name: "新しい", fields: ["分類": .words(Filed.memo)]))
    #expect(item.text == "新しい" && item.finding == nil && item.state == .settled)
  }

  @Test func givesBackOnlyWhatNoOneChangedSince() {
    let change = CardEdits.Change(id: "", name: "x", fields: ["メモ": .words("y")])
    var wrote = soba
    wrote.take(change)
    var now = wrote
    now.giveBack(change, from: soba, wrote: wrote)
    #expect(now.note == "静か" && now.name == "そば処")
    now = wrote
    now.note = "自分で"
    now.finding?.name = "自分の名"
    now.giveBack(change, from: soba, wrote: wrote)
    #expect(now.note == "自分で" && now.name == "自分の名")
    now = wrote
    now.giveBack(.init(id: "", fields: ["席": .number(1)]), from: soba, wrote: wrote)
    #expect(now.note == "y" && now.name == "x")
  }

  @Test func tellsWhatChangesAndNothingElse() {
    let all = soba.rows(
      .init(
        id: "S", name: "そば", home: .note(wedding.uuidString),
        fields: ["席": .number(6), "費用": .money(1200, "JPY"), "メモ": .words("静か")]),
      called: "そば処", name)
    #expect(
      all == [
        .init(card: "S", name: "そば処", what: "名前", was: .words("そば処"), now: .words("そば")),
        .init(card: "S", name: "そば処", what: "ノート", was: .words("金沢"), now: .words("結婚式")),
        .init(
          card: "S", name: "そば処", what: "費用", was: .money(900, "JPY"), now: .money(1200, "JPY")),
        .init(card: "S", name: "そば処", what: "席", was: .words("4"), now: .words("6")),
      ])
    #expect(
      soba.rows(.init(id: "S", home: .outside, fields: ["棚": .words("s")]), called: "そば処", name)
        == [
          .init(card: "S", name: "そば処", what: "ノート", was: .words("金沢")),
          .init(card: "S", name: "そば処", what: "棚", now: .words("s")),
        ])
    #expect(
      soba.rows(
        .init(
          id: "S", name: "そば処", home: .note(trip.uuidString),
          fields: ["席": .number(4), "分類": .words("店")]), called: "そば処", name
      ).isEmpty)
  }

  @Test func keepsWhatThePersonSaidWhenItIsReadAnew() throws {
    let new = Filed(
      project: wedding, kind: "会場",
      facts: [
        Fact(name: Filed.cost, text: "5000 JPY", source: .written),
        Fact(name: "席", text: "80", source: .guessed),
      ])
    let kept = new.keeping(try #require(soba.filed))
    #expect(kept.kind == "会場" && kept.text(Filed.cost) == "5000 JPY" && kept.text("席") == "4")
  }

  @Test func tellsClaudeHowItEnded() throws {
    let rows: [Block.Changes.Row] = [
      .init(name: "そば処", what: "費用", was: .money(900, "JPY"), now: .number(4)),
      .init(name: "電話", what: Block.Changes.todo),
      .init(name: "昼", what: Block.Changes.plan, now: .words("2027-01-16T12:00")),
    ]
    let asked = Block.changes(.init(rows: rows, state: .asked, seers: "ゆき"))
    #expect(
      asked.told
        == "[カードの変更(本人の返事を待っている。まだ変えていない): 「そば処」の費用を 900 JPY から 4 へ、やること「電話」を足す、予定「昼」を足す(2027-01-16T12:00)]"
    )
    let ends: [(Block.Changes.State, String)] = [
      (.done, "変えた"), (.undone, "元に戻した"), (.dropped, "変えていない"), (.failed, "変えられなかった"),
    ]
    for (state, words) in ends {
      #expect(Block.changes(.init(rows: rows, state: state)).told.contains(words))
    }
    #expect(try JSONDecoder().decode(Block.self, from: JSONEncoder().encode(asked)) == asked)
  }

  @Test func asksForTheCalendarAndForWhatOthersSee() {
    let seen = { (edits: CardEdits, home: UUID?, isHidden: Bool) in
      edits.seenIn(homeOf: { _ in home }, isHidden: { _ in isHidden }, isSeen: { $0 == trip })
    }
    let note = CardEdits.Change(id: "A", fields: ["メモ": .words("m")])
    let toTrip = CardEdits.Change(id: "A", home: .note(trip.uuidString))
    #expect(seen(edits(note), nil, false).isEmpty && seen(edits(note), wedding, false).isEmpty)
    #expect(seen(edits(note), trip, false) == [trip])
    #expect(seen(edits(.init(id: "A", home: .outside)), trip, false) == [trip])
    #expect(seen(edits(toTrip), wedding, false) == [trip])
    #expect(seen(edits(toTrip), wedding, true).isEmpty)
    var todo = CardEdits()
    todo.take([.add(.init(name: "x", home: trip.uuidString))])
    #expect(seen(todo, nil, true) == [trip] && !todo.needsWord(seenIn: []))
    #expect(todo.needsWord(seenIn: [trip]))
    var plan = CardEdits()
    plan.take([.add(.init(name: "x", starts: .now))])
    #expect(plan.needsWord(seenIn: seen(plan, nil, false)))
  }
}
