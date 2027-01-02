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
        == .add(.init(id: "n", name: "電話", home: "N", about: "A")))
    let starts = try #require(KeptItem.day("2027-01-16T12:00")).date
    #expect(
      try read(#"{"does":"add","id":"n","kind":"予定","name":"そば","at":"2027-01-16T12:00"}"#)
        == .add(.init(id: "n", name: "そば", starts: starts)))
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
    let moved = edits(.init(id: "A", home: .note("N")), .init(id: "A", name: "x"))
    #expect(moved.changes == [.init(id: "A", name: "x", home: .note("N"))])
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

  @Test func isNotReadAnewOnceSomethingOfItWasTakenAway() {
    var item = soba
    item.state = .waiting
    item.take(.init(id: "", fields: ["人数": .nothing, "席": .number(3), "分類": .words("昼")]))
    #expect(item.state == .waiting)
    item.take(.init(id: "", fields: ["費用": .nothing]))
    #expect(item.state == .settled && item.filed?.text(Filed.cost) == nil)
    item = soba
    item.filed?.kind = nil
    item.state = .waiting
    item.take(.init(id: "", fields: ["費用": .nothing]))
    #expect(item.filed?.kind == Filed.other)
  }
  @Test func takesAllThatIsKnownAlongToAnotherProject() {
    var item = soba
    item.go(to: wedding)
    var filed = soba.filed
    filed?.project = wedding
    #expect(item.filed == filed)
    item.go(to: nil)
    #expect(item.filed == nil)
    item.go(to: trip)
    #expect(item.filed == Filed(project: trip))
  }

  private enum Way { case stays, goes(UUID?) }
  /// `change` done to `old`, then what the person did, and then put back.
  private func back(
    _ old: KeptItem, _ change: CardEdits.Change, _ way: Way = .stays,
    _ person: (inout KeptItem) -> Void = { _ in }
  ) -> KeptItem {
    var wrote = old
    if case .goes(let project) = way { wrote.go(to: project) }
    wrote.take(change)
    var now = wrote
    person(&now)
    now.giveBack(change, from: old, wrote: wrote)
    return now
  }
  @Test func givesBackAllOfIt() {
    let soba = soba
    let fields: [String: Worth] = [
      "メモ": .words("m"), "費用": .nothing, "席": .number(9), "分類": .words("昼"), "階": .number(2),
    ]
    #expect(back(soba, .init(id: "", name: "x", fields: fields)) == soba)
    let away = CardEdits.Change(
      id: "", name: "x", home: .note(wedding.uuidString), fields: fields)
    #expect(back(soba, away, .goes(wedding)) == soba)
    let out = CardEdits.Change(
      id: "", home: .outside, fields: ["メモ": .words("m"), "棚": .words("s")])
    #expect(back(soba, out, .goes(nil)) == soba)
  }
  @Test func givesBackWhatWasReadBeforeItWentIntoAProject() {
    var loose = soba
    (loose.filed, loose.shelf, loose.state) = (nil, "s", .unread)
    let change = CardEdits.Change(id: "", home: .note(trip.uuidString))
    let now = back(loose, change, .goes(trip)) { item in
      item.filed = Filed(project: trip, kind: "店", facts: [])
      item.finding?.name = "読んだ名"
      item.shops = [.init(name: "店")]
      item.state = .found
    }
    #expect(now == loose)
  }
  @Test func givesBackTheWordsOfWhatWasMadeAMemo() {
    let text = "もとの文"
    var found = soba
    found.text = text
    let change = CardEdits.Change(id: "", name: "x", fields: ["分類": .words(Filed.memo)])
    #expect(back(found, change) == found)
    let memo = KeptItem(text: text, state: .settled, filed: Filed(project: trip, kind: Filed.memo))
    #expect(back(memo, .init(id: "", name: "x")) == memo)
  }
  @Test func keepsWhatCameAfterTheChange() {
    let link = KeptItem(link: URL(string: "https://example.com"))
    let named = CardEdits.Change(id: "", name: "x")
    var wrote = link
    wrote.take(named)
    var item = wrote
    item.text = "届いた文"
    item.giveBack(named, from: link, wrote: wrote)
    #expect(item.text == "届いた文" && item.finding == link.finding)

    let out = CardEdits.Change(id: "", home: .outside)
    wrote = soba
    wrote.filed = nil
    item = wrote
    item.filed = Filed(project: UUID())
    item.state = .waiting
    item.giveBack(out, from: soba, wrote: wrote)
    #expect(item.filed?.kind == nil)
  }
  @Test func isReadAfterAllOnceItsNameIsGivenBack() {
    var filed = KeptItem(link: URL(string: "https://example.com"))
    filed.filed = Filed(project: trip)
    #expect(back(filed, .init(id: "", name: "x")) == filed)
    let new = KeptItem(link: URL(string: "https://example.com"))
    #expect(back(new, .init(id: "", name: "x")) == new)
  }
  @Test func keepsWhatThePersonMadeOfItInTheProjectItCameTo() {
    var loose = soba
    loose.filed = nil
    let change = CardEdits.Change(id: "", home: .note(trip.uuidString))
    let now = back(loose, change, .goes(trip)) { item in
      item.finding?.name = "自分の名"
      item.filed?.set(Filed.cost, "1 JPY", .said)
    }
    #expect(now.filed == nil && now.name == "自分の名")
  }
  @Test func isStillReadWhereThePersonTookItSince() {
    var loose = soba
    loose.filed = nil
    // As `Bag.move` leaves it.
    var wrote = loose
    wrote.go(to: trip)
    wrote.state = .waiting
    var now = wrote
    now.filed?.project = wedding
    now.giveBack(.init(id: "", home: .note(trip.uuidString)), from: loose, wrote: wrote)
    #expect(now.filed?.project == wedding && now.state == .waiting)
  }
  @Test func hasAKindWhenItWillNotBeRead() {
    var item = soba
    item.filed?.kind = nil
    item.state = .waiting
    let kind = CardEdits.Change(id: "", fields: ["分類": .words("昼")])
    #expect(back(item, kind) { $0.state = .found }.filed?.kind == Filed.other)
    #expect(back(item, kind) == item)
    item.take(.init(id: "", name: "x"))
    #expect(item.state == .settled && item.filed?.kind == Filed.other)
  }
  @Test func leavesWhatThePersonDidSince() {
    let fields: [String: Worth] = [
      "メモ": .words("m"), "費用": .money(1200, "JPY"), "席": .number(9), "分類": .words("昼"),
    ]
    let now = back(soba, .init(id: "", name: "x", fields: fields)) { item in
      item.note = "自分で"
      item.finding?.name = "自分の名"
      item.filed?.kind = "夜"
      item.filed?.set("席", "7", .said)
    }
    #expect(now.note == "自分で" && now.name == "自分の名" && now.filed?.kind == "夜")
    #expect(now.filed?.text("席") == "7" && now.filed?.text(Filed.cost) == "900 JPY")
    let noted = back(soba, .init(id: "", fields: ["メモ": .words("m")])) { item in
      item.go(to: wedding)
      item.filed?.set(Filed.cost, "1 JPY", .said)
    }
    #expect(noted.note == "静か" && noted.filed?.project == wedding)
    #expect(noted.filed?.text(Filed.cost) == "1 JPY")
    let other = UUID()
    let moved = back(soba, .init(id: "", home: .note(wedding.uuidString)), .goes(wedding)) {
      $0.go(to: other)
    }
    #expect(moved.filed?.project == other)
    var loose = soba
    (loose.filed, loose.shelf) = (nil, "s")
    let shelved = CardEdits.Change(id: "", fields: ["棚": .words("t")])
    #expect(back(loose, shelved).shelf == "s")
    #expect(back(loose, shelved) { $0.shelf = "u" }.shelf == "u")
  }

  @Test func isNoLongerAskedOnceTheAppWasClosed() {
    let rows = [Block.Changes.Row(card: "a", name: "電話", what: Block.Changes.todo)]
    let bit = { (state: Block.Changes.State) in
      KeptTalk.Bit.block(.changes(.init(rows: rows, state: state)))
    }
    var talk = KeptTalk()
    talk.messages = [
      .init(id: 1, kind: .said("?", about: nil)),
      .init(id: 2, kind: .answer([.words("w"), bit(.done), bit(.asked)])),
    ]
    talk.dropAsked()
    let states = talk.messages.flatMap { message -> [Block.Changes.State] in
      guard case .answer(let bits) = message.kind else { return [] }
      return bits.compactMap {
        if case .block(.changes(let changes)) = $0 { changes.state } else { nil }
      }
    }
    #expect(states == [.done, .dropped])
  }
  @Test func leavesOutAStateOfANewerVersion() throws {
    let json = #"{"type":"changes","changes":{"rows":[],"state":"thought over"}}"#
    #expect(try JSONDecoder().decode(Block.self, from: Data(json.utf8)) == .unknown)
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
          .init(card: "S", name: "そば処", what: "分類", was: .words("店")),
          .init(card: "S", name: "そば処", what: "棚", now: .words("s")),
          .init(card: "S", name: "そば処", what: "費用", was: .money(900, "JPY")),
          .init(card: "S", name: "そば処", what: "席", was: .words("4")),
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
    #expect(new.keeping(Filed(project: wedding)).kind == "会場")
    let kept = new.keeping(try #require(soba.filed))
    #expect(kept.kind == "店" && kept.text(Filed.cost) == "5000 JPY" && kept.text("席") == "4")
  }

  @Test func tellsClaudeHowItEnded() throws {
    let rows: [Block.Changes.Row] = [
      .init(card: "S", name: "そば処", what: "費用", was: .money(900, "JPY"), now: .number(4)),
      .init(card: "a", name: "電話", what: Block.Changes.todo, home: "金沢", about: "そば処"),
      .init(card: "b", name: "昼", what: Block.Changes.plan, now: .words("2027-01-16T12:00")),
    ]
    let asked = Block.changes(.init(rows: rows, state: .asked, seers: "ゆき"))
    #expect(
      asked.told
        == "[カードの変更(本人の返事を待っている。まだ変えていない): 「そば処」の費用を 900 JPY から 4 へ、やること「電話」を足す(ノート「金沢」、「そば処」について)、予定「昼」を足す(2027-01-16T12:00)]"
    )
    let ends: [(Block.Changes.State, String)] = [
      (.done, "変えた"), (.undone, "変えた後で、本人が元に戻した"), (.dropped, "変えていない"), (.failed, "変えられなかった"),
      (.gone, "変えられなかった"),
    ]
    for (state, words) in ends {
      #expect(Block.changes(.init(rows: rows, state: state)).told.hasPrefix("[カードの変更(\(words)): "))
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
    todo.take([.add(.init(id: "n", name: "x", home: trip.uuidString))])
    #expect(seen(todo, nil, true) == [trip] && !todo.needsWord(seenIn: [], isPlan: { _ in false }))
    #expect(todo.needsWord(seenIn: [trip], isPlan: { _ in false }))
    for (note, isAsked) in [(Worth.nothing, true), (.words("m"), false)] {
      var edits = CardEdits()
      edits.take([.change(.init(id: "A", fields: [CardEdits.note: note]))])
      #expect(edits.needsWord(seenIn: [], isPlan: { _ in false }) == isAsked)
    }
    var memo = CardEdits()
    memo.take([.write(.init(id: "A", memos: [.init(text: "m")], gone: []))])
    #expect(seen(memo, trip, false) == [trip] && seen(memo, trip, true).isEmpty)
    #expect(!memo.needsWord(seenIn: [], isPlan: { _ in false }))
    memo.take([.write(.init(id: "A", memos: [], gone: ["1"]))])
    #expect(memo.needsWord(seenIn: [], isPlan: { _ in false }))
    var plan = CardEdits()
    plan.take([.add(.init(id: "n", name: "x", starts: .now))])
    #expect(plan.needsWord(seenIn: seen(plan, nil, false), isPlan: { _ in false }))
  }
}
