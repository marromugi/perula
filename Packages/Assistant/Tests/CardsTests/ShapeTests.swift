import Foundation
import Testing
import Together

@testable import Cards

extension Book {
  /// Puts a card in and gives its id, which is its name.
  @discardableResult
  mutating func add(
    _ name: String, _ kind: String, in home: String? = nil, _ more: [Slot: Value] = [:]
  )
    -> Card.ID
  {
    var values: [Slot: Value?] = [.name: .text(name), .kind: .text(kind)]
    if let home { values[.home] = .card(home) }
    for (slot, value) in more { values[slot] = value }
    set(name, values)
    return name
  }
}
private func names(_ cards: [Card]) -> [String] { cards.compactMap(\.name) }
private func yen(_ amount: Decimal) -> Value { .money(amount, currency: "JPY") }

/// Uses that were not thought of when the form was made. Each asks what a person would ask of it.
struct Shapes {
  private var book = Book(me: "a")

  @Test mutating func oneSongStandsElsewhereInEachList() {
    for list in ["朝", "夜"] { book.add(list, "ノート") }
    for (song, morning, night) in [("い", 1, 3), ("ろ", 2, 1), ("は", 3, 2)] {
      let order = [Slot.shown(in: "朝"): morning, .shown(in: "夜"): night]
      book.add(song, "もの", order.mapValues { .number(Decimal($0), unit: nil) })
    }
    let now = book.reading()
    #expect(names(now.cards(in: "朝")) == ["い", "ろ", "は"])
    #expect(names(now.cards(in: "夜")) == ["ろ", "は", "い"])
  }

  @Test mutating func theSameGuestAnswersTwoPartiesDifferently() {
    book.add("空", "人")
    for (party, answer) in [("披露宴", "出席"), ("二次会", "欠席")] {
      book.add(party, "ノート")
      book.add(
        "\(party)の招待", "招待", in: party, [Slot("誰"): .card("空"), Slot("返事"): .text(answer)])
    }
    let answers = book.reading().pointing(at: "空").map { $0.card["返事"] }
    #expect(Set(answers) == [.text("出席"), .text("欠席")])
  }

  @Test mutating func onlyThisWeeksLessonIsMoved() {
    book.add("ピアノ", "予定", [Slot("繰り返し"): .text("毎週水曜"), Slot("時刻"): .text("17:00")])
    book.add(
      "今週だけ", "予定",
      [
        Slot("もと"): .card("ピアノ"), Slot("本来の日"): .day("2026-07-15"),
        Slot("日時"): .moment("2026-07-17T18:00", zone: nil),
      ])
    let moved = book.reading().pointing(at: "ピアノ").first { $0.card["本来の日"] == .day("2026-07-15") }
    #expect(moved?.card["日時"] == .moment("2026-07-17T18:00", zone: nil))
  }

  @Test mutating func aKindNobodyMadeWorksLikeAnyOther() {
    book.add("温室", "ノート")
    book.add("モンステラ", "植物", in: "温室", [Slot("水やり"): .number(7, unit: "日")])
    book.add("挿し木", "植物", in: "モンステラ", [Slot("親株"): .card("モンステラ")])
    #expect(names(book.reading().cards(in: "温室", deep: true)) == ["モンステラ", "挿し木"])
  }

  @Test mutating func aRenamedColumnKeepsWhatWasWrittenAlsoAfterTheCardMoves() {
    book.add("本", "ノート")
    book.add("友だちに貸した", "ノート")
    var column = Column(id: "c1", name: "評価", type: "number")
    book.set(column, in: "本")
    book.add("小説", "もの", in: "本", [Slot("c1"): .number(4, unit: nil)])
    column.name = "おすすめ度"
    book.set(column, in: "本")
    #expect(book.reading().columns(in: "本") == [column])
    book.set("小説", [.home: .card("友だちに貸した")])
    #expect(book.reading().card("小説")?["c1"] == .number(4, unit: nil))
  }

  @Test mutating func aChapterHasTheColumnsOfTheNotesAroundIt() {
    book.add("家", "ノート")
    book.add("台所", "ノート", in: "家")
    let (outer, inner) = (
      Column(id: "x", name: "箱", type: "text"), Column(id: "a", name: "割れ物", type: "flag")
    )
    book.set(outer, in: "家")
    book.set(inner, in: "台所")
    #expect(book.reading().columns(in: "台所") == [outer, inner])
  }

  @Test mutating func twoSavedPostsOfOneShopBecomeOne() {
    book.add("行きたい店", "ノート")
    book.add("投稿1", "もの", in: "行きたい店", [Slot("住所"): .text("一丁目")])
    book.add("投稿2", "もの", in: "行きたい店", [Slot("予算"): yen(3000)])
    book.add("記念日", "予定", [Slot("どこで"): .card("投稿2")])
    book.join("投稿2", with: "投稿1")
    let now = book.reading()
    #expect(names(now.cards(in: "行きたい店")) == ["投稿1"])
    #expect(now.card("投稿2")?.name == "投稿1" && now.card("投稿2")?["予算"] == yen(3000))
    #expect(now.pointing(at: "投稿1").map(\.card.name) == ["記念日"])
    book.separate("投稿1")
    #expect(book.reading().cards(in: "行きたい店").count == 2)
  }

  @Test mutating func whatWasPaidInTwoCurrenciesIsNotMixed() {
    book.add("旅", "ノート")
    book.add("一日目", "ノート", in: "旅")
    book.add("宿", "記録", in: "一日目", [Slot("額"): yen(18000)])
    book.add("昼", "記録", in: "一日目", [Slot("額"): .money(20.5, currency: "USD")])
    book.add("土産", "記録", in: "旅", [Slot("額"): yen(1200)])
    let now = book.reading()
    #expect(now.total("額", of: now.cards(in: "旅", deep: true)) == ["JPY": 19200, "USD": 20.5])
  }

  @Test mutating func aCardShownInTwoPlacesOfOneNoteIsCountedOnce() {
    book.add("旅", "ノート")
    book.add("費用", "ノート", in: "旅")
    book.add("宿", "記録", in: "費用", [Slot("額"): yen(100), .shown(in: "旅"): .flag(true)])
    let now = book.reading()
    #expect(now.total("額", of: now.cards(in: "旅", deep: true)) == ["JPY": 100])
  }

  @Test func columnsKeepTheirOrderAndHowManyTheyHold() {
    var book = Book(me: "a")
    let columns = [
      Column(id: "2", name: "点", type: "number", holds: .each, order: 1),
      Column(id: "1", name: "写真", type: "picture", holds: .many, order: 2),
    ]
    for column in columns { book.set(column, in: "本") }
    #expect(book.reading().columns(in: "本") == columns)
  }
  @Test func amountsInTwoUnitsAreNotMixed() {
    var book = Book(me: "a")
    let amounts: [(Decimal, String?)] = [(1, "kg"), (2, "kg"), (3, "個"), (4, nil)]
    for (count, amount) in amounts.enumerated() {
      book.set("\(count)", [Slot("量"): .number(amount.0, unit: amount.1)])
    }
    let now = book.reading()
    #expect(now.total("量", of: Array(now.cards.values)) == ["kg": 3, "個": 3, "": 4])
  }
}
