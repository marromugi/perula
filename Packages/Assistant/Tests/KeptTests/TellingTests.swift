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
      items: [.init(id: "i1", name: "ラーメン", price: 980)],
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
      Telling.unseen(Permits { key in yes.contains { $0.key == key } })
    }
    #expect(told().contains("ノートの記録") && told().contains("頼みごと"))
    #expect(told(.records).contains("頼みごと") && !told(.records).contains("ノートの記録"))
    #expect(!told(.records, .todos).contains("見せていない"))
    #expect(told(.records, .todos).contains("カレンダー"))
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
    #expect(card.fields["明細"] == .list([.parts(["名前": .words("ラーメン"), "額": .number(980)])]))
    #expect(card.fields["分担"] == .list([.parts(["人": .words("ゆき"), "額": .number(490)])]))
    #expect(card.shown == [trip.id.uuidString])
    let note = try #require(all.cards.first { $0.name == "家計簿" })
    #expect(note.columns == [.init(name: "店", type: "place"), .init(name: "合計", type: "money")])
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
  @Test func comesBackAsItWasWritten() throws {
    let kept = Remembered(memories: [.init(id: "a", about: "me", text: "x", at: .distantPast)])
    #expect(try JSONDecoder().decode(Remembered.self, from: JSONEncoder().encode(kept)) == kept)
  }
}

struct DoingsTests {
  private var kept = Remembered(memories: [
    .init(id: "a", about: "me", text: "x"), .init(id: "b", about: "me", text: "y"),
  ])
  private var doings = Doings()

  @Test mutating func tellsWhatClaudeDidNotShow() throws {
    doings.take(
      [
        .init(does: .remember, id: "new1", about: "me", text: "n1"),
        .init(does: .remember, id: "new2", about: "me", text: "n2"),
        .init(does: .remember, id: "a", about: "me", text: "xx"),
      ], into: &kept)
    let shown = doings.show([.words("w"), .memories([.init(id: "new1", text: "n1")])])
    guard case .memories(let memories) = shown[1] else { Issue.record("no memories"); return }
    #expect(memories.map(\.id) == [kept.memories[2].id])
    #expect(doings.untold(in: kept).map(\.text) == ["n2", "xx"])
    #expect(doings.untold(in: kept).isEmpty && doings.forgotten(in: kept).isEmpty)
  }

  /// What was shown is told of again once another script wrote over it.
  @Test mutating func tellsWhatWasWrittenOverAfterItWasShown() {
    doings.take([.init(does: .remember, id: "new1", about: "me", text: "n")], into: &kept)
    _ = doings.show([.memories([.init(id: "new1", text: "n")])])
    doings.take([.init(does: .remember, id: "new1", about: "me", text: "m")], into: &kept)
    #expect(doings.untold(in: kept).map(\.text) == ["m"])
  }

  @Test mutating func tellsWhatWasForgottenAndPutsItBack() {
    doings.take(
      [
        .init(does: .remember, id: "new1", about: "me", text: "n"),
        .init(does: .forget, id: "new1"), .init(does: .forget, id: "b"),
      ], into: &kept)
    let gone = doings.forgotten(in: kept)
    #expect(gone.map(\.id) == ["b"] && doings.untold(in: kept).isEmpty)
    #expect(doings.forgotten(in: kept).isEmpty)
    kept.restore(gone)
    kept.restore(gone)
    #expect(kept.memories.map(\.id) == ["a", "b"])
  }
}
