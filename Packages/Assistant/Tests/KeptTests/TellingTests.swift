import Assistant
import Cards
import Foundation
import Testing

@testable import Kept

struct TellingTests {
  private static let tokyo = TimeZone(identifier: "Asia/Tokyo") ?? .gmt
  private static let at = Date(timeIntervalSince1970: 1_797_919_200)  // 2026-12-22T15:00+09:00
  private static func id(_ n: Int) -> UUID {
    UUID(uuidString: "00000000-0000-0000-0000-\(String(format: "%012d", n))") ?? UUID()
  }

  private let trip = Project(id: id(1), at: at, name: "旅行")
  private let shop = Field(id: id(20), name: "店", type: .place)
  private let sum = Field(id: id(21), name: "合計", type: .money)
  private let gone = Field(id: id(22), name: "ひみつの欄", type: .text, isHidden: true)
  private var ramen: KeptItem {
    var item = KeptItem(
      id: Self.id(3), at: Self.at.addingTimeInterval(60), note: "気になる",
      pictures: ["picture-file.jpg"], state: .found,
      shops: [
        .init(
          id: Self.id(4), name: "麺屋", area: "渋谷", address: "架空町1-2-3", latitude: 35.5,
          longitude: 139.5, isSure: true)
      ],
      filed: Filed(
        project: trip.id, kind: "店",
        facts: [
          Fact(name: Filed.cost, text: "1200 JPY", source: .written),
          Fact(name: "席", text: "8", source: .said),
        ]))
    item.wordsInPicture = "写真にあった字"
    (item.wasThere, item.said, item.went) = (
      true, Self.at, Date(timeIntervalSince1970: 1_700_000_000)
    )
    return item
  }
  private var paid: Entry {
    Entry(
      id: Self.id(6), at: Self.at, notebook: Self.id(2),
      values: [
        shop.id: .init(text: "麺屋", source: .written), sum.id: .init(text: "980 JPY", source: .said),
        gone.id: .init(text: "かくした", source: .said),
      ], wordsInPicture: "レシートの字",
      items: [
        .init(id: "i1", name: "ラーメン", price: 900), .init(id: "i2", name: "たまご", price: 80),
      ],
      split: [.init(name: "ゆき", amount: 490)], project: trip.id)
  }
  private var book: Book.Reading {
    Carried(
      [ramen], ProjectsFile(projects: [trip]),
      NotebooksFile(
        books: [
          Notebook(
            id: Self.id(2), at: Self.at, name: "家計簿", isMoney: true, fields: [shop, sum, gone])
        ], entries: [paid]),
      [Arrival(id: Self.id(7), title: "予約", starts: Self.at, kept: ramen.id)],
      [Place(id: "home", name: "うち", latitude: 35.6, longitude: 139.6)], me: "a"
    ).book.reading()
  }
  private func telling(_ yes: Permits.Kind..., memories: [Remembered.Memory] = []) -> Telling {
    Telling(
      book, memories, permits: Permits { key in yes.contains { $0.key == key } ? true : nil },
      in: Self.tokyo)
  }

  /// Among others only what all of them see is told, and of it only what they are given.
  @Test func tellsAmongOthersOnlyWhatTheyAllSee() throws {
    let yes = Permits { _ in true }
    let memories = [Remembered.Memory(id: "m", about: Remembered.me, text: "静かな店")]
    let plan = Telling.CalendarPlan(
      id: "a", title: "歯医者", start: Self.at, end: Self.at + 60, isAllDay: false, place: nil,
      calendar: "自分")
    let told = Telling(
      book, memories, calendar: [plan], permits: yes, among: [Self.id(3).uuidString],
      in: Self.tokyo)
    #expect(told.cards.map(\.id) == [Self.id(3).uuidString] && told.memories.isEmpty)
    let fields = try #require(told.cards.first).fields
    #expect(fields[Filed.cost] != nil && fields["メモ"] == .words("気になる"))
    #expect(fields["席"] == nil && fields["作った時"] == nil && fields["写真の文字"] == nil)
    #expect(Telling(book, memories, calendar: [plan], permits: yes, among: []).cards.isEmpty)
    #expect(
      Telling(book, [], permits: Permits { _ in nil }, among: [Self.id(3).uuidString]).cards.isEmpty
    )
  }

  @Test func othersHearOnlyThatAToDoIsDone() {
    let all = [
      Arrival(title: "済み", answer: .yes, answered: Self.at), Arrival(title: "やめた", answer: .no),
      Arrival(title: "予約", starts: Self.at, answer: .yes),
    ]
    let book = Carried([], ProjectsFile(), NotebooksFile(), all, [], me: "a").book.reading()
    let told = Telling(
      book, [], permits: Permits { _ in true }, among: Set(all.map(\.id.uuidString))
    ).cards
    #expect(told.count == 3)
    #expect(told.filter { $0.fields["答え"] != nil }.map(\.name) == ["済み"])
    #expect(told.allSatisfy { $0.fields["答えた時"] == nil })
  }

  @Test func tellsNothingWithoutAYes() {
    #expect(telling().cards.isEmpty && telling(.words, .pictures, .plans, .receipts).cards.isEmpty)
  }

  @Test func tellsOnlyTheKindsThatWereLetGo() {
    let kinds = { (telling: Telling) in Set(telling.cards.map(\.kind)) }
    #expect(kinds(telling(.collected)) == ["もの", "店", "ノート"])
    #expect(telling(.collected).cards.contains { $0.name == "家計簿" } == false)
    #expect(kinds(telling(.records)) == ["ノート", "記録"])
    #expect(telling(.records).cards.contains { $0.name == "旅行" } == false)
    #expect(kinds(telling(.todos)) == ["予定"])
  }

  @Test func saysWhatIsNotAmongTheCards() {
    let told = { (yes: Permits.Kind...) in
      Telling.unseen(Permits { key in yes.contains { $0.key == key } }, isCalendarOpen: true)
    }
    #expect(told().contains("ノートの記録") && told().contains("頼みごと"))
    #expect(told(.records).contains("頼みごと") && !told(.records).contains("ノートの記録"))
    #expect(told(.records, .todos).contains("見せていないもの: カレンダー"))
    #expect(!told(.records, .todos, .plans).contains("見せていない"))
    #expect(told(.plans).contains("365 日先まで"))
    let closed = Telling.unseen(Permits { _ in true }, isCalendarOpen: false)
    #expect(closed.contains("許可されていない") && !closed.contains("日先まで"))
    #expect(told(.records, .todos).contains("行った所は、この会話からは見えない。設定を変えても"))
    #expect(told(.records, .todos).hasSuffix("聞かれていない時は、見えないことに触れない。"))
  }

  @Test func tellsTheCalendarOnlyWithAYesAndAfterTheCards() {
    let calendar = [
      Telling.CalendarPlan(
        id: "a", title: "歯医者", start: Self.at, end: Self.at + 1800, isAllDay: false, place: "架空町",
        calendar: "自分"),
      .init(
        id: "b", title: "連休", start: Self.at - 15 * 3600, end: Self.at + 33 * 3600, isAllDay: true,
        place: "", calendar: "祝日"),
    ]
    let told = { (yes: [Permits.Kind]) in
      Telling(
        book, [], calendar: calendar,
        permits: Permits { key in yes.contains { $0.key == key } ? true : nil }, in: Self.tokyo)
    }
    #expect(!told([.todos]).cards.contains { $0.kind == "カレンダーの予定" })
    let cards = told([.todos, .plans]).cards
    #expect(cards.map(\.kind) == ["予定", "カレンダーの予定", "カレンダーの予定"])
    #expect(cards[1].name == "歯医者" && cards[1].id == "calendar a")
    #expect(
      cards[1].fields == [
        "始まる時": .words("2026-12-22T15:00"), "終わる時": .words("2026-12-22T15:30"),
        "場所": .words("架空町"), "カレンダー": .words("自分"),
      ])
    #expect(
      cards[2].fields == [
        "日付": .words("2026-12-22"), "最後の日": .words("2026-12-23"), "カレンダー": .words("祝日"),
      ])
  }

  /// A card that is not told of leaves no trace on the others.
  @Test func pointsToNothingThatIsNotTold() throws {
    let entry = try #require(telling(.records).cards.first { $0.kind == "記録" })
    #expect(entry.shown == nil && entry.in == Self.id(2).uuidString)
    let plan = try #require(telling(.todos).cards.first)
    #expect(plan.fields["について"] == nil && plan.fields["始まる時"] == .words("2026-12-22T15:00"))
    #expect(!telling(.todos).given.contains(ramen.id.uuidString))
    let both = telling(.todos, .collected)
    #expect(
      both.cards.first { $0.kind == "予定" }?.fields["について"] == .card(ramen.id.uuidString))
  }

  @Test func tellsAThingByItsFields() throws {
    let card = try #require(telling(.collected).cards.first { $0.kind == "もの" })
    #expect(card.in == trip.id.uuidString && card.columns == nil)
    #expect(card.fields["メモ"] == .words("気になる"))
    #expect(card.fields[Filed.cost] == .money(1200, "JPY"))
    #expect(card.fields["席"] == .words("8"))
    #expect(card.fields["作った時"] == .words("2026-12-22T15:01"))
  }

  @Test func tellsARecordByTheNamesOfItsColumns() throws {
    let all = telling(.collected, .records)
    let card = try #require(all.cards.first { $0.kind == "記録" })
    #expect(card.fields["店"] == .words("麺屋") && card.fields["合計"] == .money(980, "JPY"))
    #expect(
      card.fields["明細"]
        == .list([
          .parts(["名前": .words("ラーメン"), "額": .number(900)]),
          .parts(["名前": .words("たまご"), "額": .number(80)]),
        ]))
    #expect(card.fields["分担"] == .list([.parts(["人": .words("ゆき"), "額": .number(490)])]))
    #expect(card.shown == [trip.id.uuidString])
    let note = try #require(all.cards.first { $0.name == "家計簿" })
    #expect(note.columns == [.init(name: "店", type: "place"), .init(name: "合計", type: "money")])
  }

  @Test func tellsWhatCanBePutIntoANote() {
    let takes = { (telling: Telling) in
      telling.cards.reduce(into: [:]) { $0[$1.name ?? $1.kind] = $1.takes }
    }
    #expect(
      takes(telling(.collected, .records, .todos))
        == ["旅行": ["もの", "やること", "予定"], "家計簿": ["記録"]])
    var over = trip
    over.isPutAway = true
    let away = Carried([], ProjectsFile(projects: [over]), NotebooksFile(), [], [], me: "a")
    #expect(takes(Telling(away, [], permits: Permits { _ in true })) == [:])
  }

  /// All the kinds let go, and still none of this is in what the scripts can reach.
  @Test(arguments: [
    "35.5", "139.5", "35.6", "うち", "架空町", "picture-file", "かくした", "ひみつの欄", "写真にあった字", "レシートの字",
    "written", "source", "位置", "行った", "2023-11",
  ])
  func neverTells(_ words: String) {
    #expect(!telling(.words, .collected, .records, .todos).given.contains(words))
  }

  @Test func tellsTheWordsInAPictureOnlyWithAYesToPictures() {
    #expect(telling(.records, .pictures).given.contains("レシートの字"))
    #expect(!telling(.collected, .pictures).given.contains("レシートの字"))
  }

  @Test func tellsHowFarButNotWhere() {
    var far = ramen
    far.id = Self.id(30)
    (far.shops[0].id, far.shops[0].latitude) = (Self.id(31), 35.51)
    var two = far
    two.id = Self.id(40)
    two.shops = [ramen.shops[0], far.shops[0]]
    (two.shops[0].id, two.shops[1].id) = (Self.id(41), Self.id(42))
    let book = Carried(
      [ramen, far, two], ProjectsFile(), NotebooksFile(), [], [], me: "a"
    ).book.reading()
    let all = Telling(book, [], permits: Permits { _ in true })
    #expect(all.spots.distance(ramen.id.uuidString, far.id.uuidString) == 1112)
    #expect(all.spots.distance(Self.id(4).uuidString, Self.id(31).uuidString) == 1112)
    #expect(all.spots.distance(ramen.id.uuidString, two.id.uuidString) == nil)
    let none = Telling(book, [], permits: Permits { _ in nil })
    #expect(none.spots.distance(ramen.id.uuidString, far.id.uuidString) == nil)
  }

  @Test func tellsWhatIsRememberedOnlyOfWhatIsTold() {
    let all = [
      Remembered.Memory(id: "a", about: "me", text: "x"),
      .init(id: "b", about: ramen.id.uuidString, text: "y"),
      .init(id: "c", about: "gone", text: "z"),
    ]
    #expect(telling(.collected, memories: all).memories.map(\.id) == ["a", "b"])
    #expect(telling(.records, memories: all).memories.map(\.id) == ["a"])
  }

  @Test func putsTheNewestFirstAndCallsThemAsTheScriptsDo() {
    let all = telling(.collected, .records, .todos)
    #expect(all.cards.first?.id == ramen.id.uuidString)
    #expect(all.shortID(of: ramen.id.uuidString) == "c1" && all.shortID(of: "gone") == nil)
    #expect(telling(.collected, .records, .todos).given == all.given)
  }

  /// A field that is new has to be added here too, and to what the person is told is sent.
  @Test func tellsTheseFieldsAndNoOthers() {
    #expect(
      Set(Telling.fields).subtracting(Filed.names) == [
        "作った時", "日付", "しまった", "分類", "棚", "リンク", "本文", "メモ", "要約", "始まり", "終わり", "営業時間", "地域",
        "駅", "確か", "頼んだ言葉", "始まる時", "について", "答え", "答えた時",
      ])
    let names = Set(telling(.collected, .records, .todos, .pictures).cards.flatMap(\.fields.keys))
    #expect(
      names == [
        "作った時", "しまった", "メモ", "分類", Filed.cost, "席", "地域", "確か", "始まる時", "について", "店", "合計", "明細",
        "分担", "写真の文字",
      ])
  }

  @Test func aToDoIsToldOnlyWithAYesToToDos() {
    let todo = Arrival(id: Self.id(50), title: "牛乳", kept: ramen.id, project: trip.id)
    let book = Carried(
      [ramen], ProjectsFile(projects: [trip]), NotebooksFile(), [todo], [], me: "a"
    ).book.reading()
    let told = { (yes: Permits.Kind) in
      Telling(book, [], permits: Permits { $0 == yes.key ? true : nil })
    }
    #expect(told(.todos).cards.map(\.kind) == ["やること"])
    #expect(!told(.collected).given.contains("牛乳"))
    #expect(!told(.todos).given.contains(trip.id.uuidString))
    #expect(!told(.todos).given.contains(ramen.id.uuidString))
  }

  /// What the person wrote as a fact doesn't take the place of the app's own field of that name.
  @Test func aFactDoesNotHideAFieldOfTheSameName() {
    var item = ramen
    item.filed?.facts.append(Fact(name: "メモ", text: "べつの字", source: .said))
    let book = Carried(
      [item], ProjectsFile(projects: [trip]), NotebooksFile(), [], [], me: "a"
    ).book.reading()
    let all = Telling(book, [], permits: Permits { _ in true })
    #expect(all.cards.first { $0.kind == "もの" }?.fields["メモ"] == .words("気になる"))
  }

  @Test func ofTwoColumnsOfOneNameTheFirstIsTold() {
    let columns = [
      Field(id: Self.id(60), name: "欄", type: .text),
      Field(id: Self.id(61), name: "欄", type: .text),
    ]
    let entry = Entry(
      id: Self.id(62), at: Self.at, notebook: Self.id(63),
      values: [
        columns[0].id: .init(text: "先", source: .said),
        columns[1].id: .init(text: "後", source: .said),
      ])
    let file = NotebooksFile(
      books: [Notebook(id: Self.id(63), at: Self.at, name: "帳面", isMoney: true, fields: columns)],
      entries: [entry])
    let book = Carried([], ProjectsFile(), file, [], [], me: "a").book.reading()
    let told = Telling(book, [], permits: Permits { _ in true }).cards.first { $0.kind == "記録" }
    #expect(told?.fields["欄"] == .words("先"))
    #expect(told?.columns == nil && told?.fields["明細"] == nil && told?.fields["分担"] == nil)
  }

  @Test func isWrittenAsTheScriptsReadIt() throws {
    let given = try #require(
      try JSONSerialization.jsonObject(with: Data(telling(.records).given.utf8)) as? [String: Any])
    let cards = try #require(given["cards"] as? [[String: Any]])
    let fields = try #require(
      cards.first { $0["kind"] as? String == "記録" }?["fields"] as? [String: Any])
    let sum = try #require(fields["合計"] as? [String: Any])
    #expect(sum["額"] as? Double == 980 && sum["通貨"] as? String == "JPY")
  }
}

struct RememberedTests {
  @Test func keepsWhatAScriptChanged() {
    var kept = Remembered(memories: [.init(id: "a", about: "me", text: "x")])
    var names: [String: String] = [:]
    kept.take(
      [
        .init(does: .remember, id: "new1", about: "me", text: "y"),
        .init(does: .remember, id: "a", about: "me", text: "z"),
      ], names: &names)
    #expect(kept.memories.map(\.text) == ["z", "y"])
    #expect(names["new1"] == kept.memories[1].id && kept.memories[1].id != "new1")
    // The next script of the same question still calls it by its first name.
    kept.take(
      [
        .init(does: .remember, id: "new1", about: "me", text: "w"), .init(does: .forget, id: "a"),
        .init(does: .forget, id: "gone"),
      ], names: &names)
    #expect(kept.memories.map(\.text) == ["w"])
  }
  @Test func readsAChangeAsTheScriptsTellIt() throws {
    let told =
      #"[{"does":"remember","id":"new1","about":"me","text":"x"},{"does":"forget","id":"b"}]"#
    #expect(
      try JSONDecoder().decode([Remembered.Change].self, from: Data(told.utf8)) == [
        .init(does: .remember, id: "new1", about: "me", text: "x"), .init(does: .forget, id: "b"),
      ])
  }
  @Test func putsBackWhatAMemorySaid() {
    var kept = Remembered(memories: [.init(id: "a", about: "me", text: "x")])
    kept.rewrite("a", "w")
    kept.rewrite("gone", "v")
    #expect(kept.memories.map(\.text) == ["w"])
  }
  @Test func marksWhenItWasWrittenOver() {
    var kept = Remembered(memories: [.init(id: "a", about: "me", text: "x", at: .distantPast)])
    var names: [String: String] = [:]
    let now = Date(timeIntervalSince1970: 1_797_919_200)
    kept.take([.init(does: .remember, id: "a", about: "me", text: "y")], names: &names, at: now)
    #expect(kept.memories.map(\.at) == [now])
  }
  @Test func readsTheFileAsBuildsBeforeWroteIt() throws {
    let file = #"{"memories":[{"id":"a","about":"me","text":"x","at":788000000}]}"#
    #expect(
      try JSONDecoder().decode(Remembered.self, from: Data(file.utf8)).memories == [
        .init(
          id: "a", about: "me", text: "x", at: Date(timeIntervalSinceReferenceDate: 788_000_000))
      ])
  }
  @Test func comesBackAsItWasWritten() throws {
    let kept = Remembered(memories: [.init(id: "a", about: "me", text: "x", at: .distantPast)])
    #expect(try JSONDecoder().decode(Remembered.self, from: JSONEncoder().encode(kept)) == kept)
  }
}

struct DoingsTests {
  private var doings = Doings(
    Remembered(memories: [
      .init(id: "a", about: "me", text: "x"), .init(id: "b", about: "me", text: "y"),
    ]))

  private static func remember(_ id: String, _ text: String, about: String = "me")
    -> Remembered.Change
  { .init(does: .remember, id: id, about: about, text: text) }
  private static func forget(_ id: String) -> Remembered.Change { .init(does: .forget, id: id) }

  @Test mutating func tellsWhatClaudeDidNotShow() throws {
    #expect(doings.isEmpty)
    doings.take([
      Self.remember("new1", "n1"), Self.remember("new2", "n2", about: "card"),
      Self.remember("a", "xx"),
    ])
    #expect(!doings.isEmpty)
    let shown = doings.show([.words("w"), .memories([.init(id: "new1", text: "n1", of: "金沢")])])
    #expect(
      shown == [
        .words("w"), .memories([.init(id: doings.after.memories[2].id, text: "n1", of: "金沢")]),
      ])
    let untold = doings.untold { $0 == "card" ? "麺屋" : nil }
    #expect(
      untold == [
        .init(id: doings.after.memories[3].id, text: "n2", of: "麺屋"),
        .init(id: "a", text: "xx", was: "x"),
      ])
    #expect(doings.forgotten.isEmpty)
  }

  @Test mutating func showsWhatAMemorySaidBefore() {
    doings.take([Self.remember("a", "xx")])
    #expect(!doings.isEmpty)
    #expect(
      doings.show([.memories([.init(id: "a", text: "xx"), .init(id: "b", text: "y")])]) == [
        .memories([.init(id: "a", text: "xx", was: "x"), .init(id: "b", text: "y")])
      ])
    #expect(doings.untold { _ in nil }.isEmpty)
  }

  /// What was shown is told of again once another script wrote over it.
  @Test mutating func tellsWhatWasWrittenOverAfterItWasShown() {
    doings.take([Self.remember("new1", "n")])
    _ = doings.show([.memories([.init(id: "new1", text: "n")])])
    doings.take([Self.remember("new1", "m")])
    #expect(doings.untold { _ in nil }.map(\.text) == ["m"])
    #expect(doings.after.memories.map(\.text) == ["x", "y", "m"])
  }

  @Test mutating func tellsWhatWasForgottenAndPutsItBack() {
    doings.take([Self.remember("new1", "n"), Self.forget("new1"), Self.forget("b")])
    #expect(doings.forgotten.map(\.id) == ["b"] && doings.untold { _ in nil }.isEmpty)
    var kept = doings.after
    kept.restore(doings.forgotten)
    kept.restore(doings.forgotten)
    #expect(kept.memories.map(\.id) == ["a", "b"])
  }

  @Test func mendsAndDropsALookAndPutsItBack() throws {
    let old = Remembered.Form(id: "f", name: "x", when: "w", design: "{}")
    var doings = Doings(Remembered(forms: [old]))
    doings.take([.init(does: .keepForm, id: "f", name: "y", when: "w", design: "{}")])
    #expect(doings.after.forms.map(\.name) == ["y"] && doings.dropped.isEmpty)
    doings.take([.init(does: .dropForm, id: "f")])
    #expect(doings.after.forms.isEmpty && doings.dropped == [old])
    var kept = doings.after
    kept.restore(doings.dropped)
    kept.restore(doings.dropped)
    #expect(kept.forms == [old])
  }
  @Test func readsWhatWasKeptBeforeThereWereLooks() throws {
    let kept = try JSONDecoder().decode(Remembered.self, from: Data(#"{"memories":[]}"#.utf8))
    #expect(kept == Remembered())
  }

  /// Written over first, it is still what it was before the question that comes back.
  @Test(arguments: [true, false])
  mutating func bringsBackWhatWasWrittenOverAndThenForgotten(isInOneScript: Bool) {
    let changes = [Self.remember("a", "xx"), Self.forget("a")]
    if isInOneScript { doings.take(changes) } else { changes.forEach { doings.take([$0]) } }
    #expect(doings.forgotten.map(\.text) == ["x"] && doings.untold { _ in nil }.isEmpty)
  }

  @Test mutating func tellsOfOneThingForgottenAndAnotherRemembered() {
    doings.take([Self.forget("b")])
    doings.take([Self.remember("new1", "n")])
    #expect(doings.forgotten.map(\.id) == ["b"])
    #expect(doings.untold { _ in nil }.map(\.text) == ["n"])
  }
}
