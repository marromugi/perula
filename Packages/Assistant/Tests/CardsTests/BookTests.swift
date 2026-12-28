import Foundation
import Testing
import Together

@testable import Cards

struct Written {
  @Test(arguments: [
    Value.text("a|b\nc"), .text(""), .number(-2.5, unit: nil), .number(60.5, unit: "kg"),
    .money(2480, currency: "JPY"), .day("1998"), .day("2026-12"), .day("2026-12-28"),
    .moment("2026-08-01T10:00", zone: nil), .moment("2026-08-01T10:00", zone: "Asia/Tokyo"),
    .instant(Date(timeIntervalSinceReferenceDate: 788000000.123)),
    .place(latitude: 35.1, longitude: -139.25), .picture("a.jpg"), .flag(true), .flag(false),
    .card("x"), .unknown("tune|la la"),
    .link(URL(filePath: "/a|b")), .text("\u{3099}か"), .number(3, unit: "\u{301}"),
  ]) func comesBackTheSame(_ value: Value) { #expect(Value(written: value.written) == value) }

  @Test(arguments: [
    "", "text", "number|12abc|", "money|10|", "day|28.12.", "moment|2026-12-28|", "flag|2", "card|",
    "instant|nan", "place|35|", "picture|", "day|２０２６", "moment|２０２６-12-28T10:00|",
    "number|123456789012345678901234567890123456789|",
  ]) func whatCannotBeReadIsKeptAsItIs(_ written: String) {
    #expect(Value(written: written) == .unknown(written))
    #expect(Value(written: written).written == written)
  }
  @Test func aSlotComesBackTheSame() {
    for slot in [
      Slot.name, .shown(in: "n"), Slot("点", "a#b"), Slot("a#b%23", "c"), Slot("点", "\u{3099}か"),
      Slot("#\u{3099}%\u{301}23"), Slot("gone"), Slot("%gone"), Slot("%agent", "a#x"),
    ] {
      #expect(Slot(written: slot.written) == slot)
    }
  }
  /// What is written down is read by every later version, so it stays as it is here.
  @Test(arguments: [
    (Value.text("a"), "text|a"), (.number(1.5, unit: "kg"), "number|1.5|kg"),
    (.number(2, unit: nil), "number|2|"), (.money(10, currency: "JPY"), "money|10|JPY"),
    (.day("2026-12"), "day|2026-12"),
    (.moment("2026-08-01T10:00", zone: "Asia/Tokyo"), "moment|2026-08-01T10:00|Asia/Tokyo"),
    (.instant(Date(timeIntervalSinceReferenceDate: 1.5)), "instant|1.5"),
    (.place(latitude: 1.5, longitude: -2), "place|1.5|-2.0"),
    (.link(URL(filePath: "/a")), "link|file:///a"), (.picture("a.jpg"), "picture|a.jpg"),
    (.flag(true), "flag|1"), (.flag(false), "flag|0"), (.card("x"), "card|x"),
  ]) func valuesAreWrittenAsBefore(_ value: Value, _ written: String) {
    #expect(value.written == written && Value(written: written) == value)
  }
  @Test func slotsAreWrittenAsBefore() {
    let slots: [Slot] = [
      .name, .kind, .home, .same, .onlyFor, .shown(in: "n"), .person("b"),
      .source(of: .person("b")),
    ]
    #expect(
      slots.map(\.written) == [
        "name", "kind", "home", "same", "onlyFor", "shown#n", "people#b", "source#people#b",
      ])
    let column = Column(id: "c", name: "点", type: "number", holds: .many, order: 2)
    #expect(
      Dictionary(uniqueKeysWithValues: column.written.map { ($0.key.written, $0.value.written) })
        == [
          "column.name#c": "text|点", "column.type#c": "text|number", "column.holds#c": "text|many",
          "column.hidden#c": "flag|0", "column.order#c": "number|2|",
        ])
  }
  @Test func whatAnAgentWritesIsWrittenAsBefore() {
    var book = Book(me: "a")
    book.set("1", [.name: .text("x")])
    #expect(
      book.fill("1", [Slot("点", "k"): .flag(true)], from: ["1"]).map(\.fields)
        == [["%agent#a#点#k": "1|a|flag|1"]])
  }
  @Test func oneSlotWrittenInTwoWaysReadsTheSameEveryTime() {
    let words = ["f", "f#", "g", "g#"]
    for _ in 0..<20 {
      var book = Book(me: "a")
      for (count, field) in words.enumerated() {
        let text: String? = field == "g#" ? nil : "text|\(count)"
        book.take(
          Change(
            item: "1", fields: [field: text], stamp: .init(count: count + 1, by: "b"), at: .now))
      }
      #expect(book.reading().card("1")?.values == [Slot("f"): .text("1")])
    }
  }
  @Test func aFieldCanHaveAnyName() {
    var book = Book(me: "a")
    book.set("1", [Slot("gone"): .text("行った"), Slot("agent", "x"): .text("担当")])
    #expect(book.reading().card("1")?["gone"] == .text("行った"))
    #expect(book.reading().card("1")?[Slot("agent", "x")] == .text("担当"))
  }
}

struct Apart {
  private var (a, b) = (Book(me: "a"), Book(me: "b"))

  /// Both change the same thing while they can't hear each other, and hear of it after.
  private mutating func both(
    _ first: (inout Book) -> [Change], _ second: (inout Book) -> [Change]
  ) {
    let (one, two) = (first(&a), second(&b))
    for change in one { b.take(change) }
    for change in two { a.take(change) }
  }
  private mutating func tell(_ changes: [Change]) { for change in changes { b.take(change) } }
  private mutating func begin(_ names: String...) {
    for name in names { tell(a.set(name, [.name: .text(name)])) }
  }

  @Test mutating func whatBothAddToOneListStays() {
    begin("空")
    both(
      { $0.set("空", [Slot("苦手", "1"): .text("そば")]) },
      { $0.set("空", [Slot("苦手", "2"): .text("えび")]) })
    #expect(a.reading().card("空")?.all("苦手") == ["1": .text("そば"), "2": .text("えび")])
    #expect(a.reading().cards == b.reading().cards)
  }
  @Test mutating func oneRenamesAColumnWhileTheOtherTakesItOff() {
    begin("本")
    let column = Column(id: "c", name: "評価", type: "number")
    tell(a.set(column, in: "本"))
    both(
      { $0.set(Column(id: "c", name: "点", type: "number"), in: "本") },
      { $0.set(Column(id: "c", name: "評価", type: "number", isHidden: true), in: "本") })
    let both = Column(id: "c", name: "点", type: "number", isHidden: true)
    #expect(a.reading().columns(in: "本") == [both] && b.reading().columns(in: "本") == [both])
  }
  @Test mutating func notesPutInEachOtherCanStillBeOpened() {
    begin("春", "夏")
    both({ $0.set("春", [.home: .card("夏")]) }, { $0.set("夏", [.home: .card("春")]) })
    let (mine, theirs) = (a.reading(), b.reading())
    #expect(["春", "夏"].filter { mine.home(of: $0) == nil }.count == 1)
    #expect(["春", "夏"].allSatisfy { mine.home(of: $0) == theirs.home(of: $0) })
  }
  @Test mutating func cardsSaidToBeTheSameBothWaysAreOne() {
    begin("店1", "店2")
    both({ $0.join("店1", with: "店2") }, { $0.join("店2", with: "店1") })
    #expect(a.reading().cards.count == 1 && a.reading().cards == b.reading().cards)
  }
  @Test mutating func whatWasJoinedIsTakenAwayAndEmptiedAsOne() {
    begin("店1", "店2")
    tell(a.set("店1", [Slot("メモ"): .text("奥の席")]))
    a.join("店1", with: "店2")
    a.set("店2", [Slot("メモ"): nil])
    #expect(a.reading().card("店2")?["メモ"] == nil)
    a.set("店1", [Slot("メモ"): .text("窓の席")])
    #expect(a.reading().card("店2")?["メモ"] == .text("窓の席"))
    a.remove("店1")
    #expect(a.reading().cards.isEmpty)
  }
  @Test mutating func whatWasJoinedBothWaysCanBeSeparated() {
    begin("店1", "店2")
    both({ $0.join("店1", with: "店2") }, { $0.join("店2", with: "店1") })
    a.separate("店1")
    #expect(a.reading().cards.count == 2)
  }
  @Test mutating func movingOneNoteOutMovesNoOther() {
    begin("春", "夏")
    both({ $0.set("春", [.home: .card("夏")]) }, { $0.set("夏", [.home: .card("春")]) })
    let inside = a.reading().home(of: "春") == nil ? "夏" : "春"
    a.set(inside, [.home: nil])
    #expect(a.reading().home(of: "春") == nil && a.reading().home(of: "夏") == nil)
  }
  @Test mutating func takingAwayANoteOrSeparatingTwoMovesNoOther() {
    begin("A", "B", "C", "D", "E")
    // Three iPhones put each in the next, and the last of it closes a circle.
    for (count, pair) in [("A", "B"), ("B", "C"), ("C", "A")].enumerated() {
      a.take(
        Change(
          item: pair.0, fields: ["home": "card|\(pair.1)"],
          stamp: .init(count: 90 + count, by: "c"),
          at: .now))
    }
    #expect(a.reading().home(of: "C") == nil)
    // C waits, and nothing else is said of what was in the note.
    #expect(a.remove("B").map(\.item) == ["B", "C"])
    #expect(a.reading().home(of: "C") == nil && a.reading().home(of: "A") == nil)
    a.set("E", [.home: .card("D")])
    begin("F")
    a.set("D", [.home: .card("F")])
    a.join("E", with: "F")
    let home = a.reading().home(of: "D")
    a.separate("F")
    #expect(a.reading().home(of: "D") == home)
  }
  @Test mutating func aCardShownInTwoNotesThatAreTheSameHasOnePlaceInTheOrder() {
    begin("N1", "N2", "店1", "店2")
    a.set("店1", [.shown(in: "N1"): .number(1, unit: nil), .shown(in: "N2"): .number(3, unit: nil)])
    a.set("店2", [.shown(in: "N1"): .number(2, unit: nil)])
    a.join("N2", with: "N1")
    for _ in 0..<20 { #expect(a.reading().cards(in: "N1").map(\.id) == ["店1", "店2"]) }
  }
  @Test mutating func twoThatAreTheSameAreWhereTheyAreSaidToBe() {
    begin("N1", "N2", "店1", "店2")
    a.set("店1", [.home: .card("N1")])
    a.set("店2", [.home: .card("N2")])
    a.join("店2", with: "店1")
    #expect(a.reading().card("店1")?[.home] == .card("N1") && a.reading().home(of: "店2") == "N1")
  }
  @Test mutating func whatIsPutInANoteThatIsTakenAwayIsNotLost() {
    begin("箱", "鍋")
    both({ $0.remove("箱") }, { $0.set("鍋", [.home: .card("箱")]) })
    #expect(a.reading().card("鍋") != nil && a.reading().home(of: "鍋") == nil)
  }
  @Test mutating func aNewerVersionsValueIsToldOnAsItCame() throws {
    begin("曲")
    let told = a.set("曲", [Slot("調"): .unknown("tune|la")])
    let change = try #require(told.first)
    #expect(change.fields == ["調": "tune|la"])
    b.take(change)
    #expect(b.reading().card("曲")?["調"] == .unknown("tune|la"))
  }
}

struct AnyOrder {
  /// Three iPhones move, join, take away and write at random, and hear of each other in any order.
  @Test func threeEndUpWithTheSameAndEveryCardIsReached() {
    for seed in 0..<2000 as Range<UInt64> {
      var dice = Dice(state: seed)
      var books = ["a", "b", "c"].map { Book(me: $0) }
      let ids = ["1", "2", "3", "4", "5"]
      // Nobody can point to a card that has not been made.
      let made = ids.flatMap { books[0].set($0, [.name: .text($0)]) }
      for change in made { for who in 1..<3 { books[who].take(change) } }
      var said: [Change] = []
      for _ in 0..<16 {
        let who = Int.random(in: 0..<3, using: &dice)
        let id = ids.randomElement(using: &dice) ?? "1", to = ids.randomElement(using: &dice) ?? "2"
        let old = books[who].reading()
        let ofTwo = Set(
          [id, to].flatMap { old.same(as: old.id(of: $0)) + old.cards(in: $0).map(\.id) })
        switch Int.random(in: 0..<10, using: &dice) {
        case 0, 1, 2:
          said += books[who].set(id, [.name: .text(id), .home: .card(to)])
          let now = books[who].reading()
          if old.cards[id] != nil, now.cards[to] != nil, !old.isIn(to, id) {
            #expect(now.home(of: id) == to, "seed \(seed)")
          }
        case 3: said += books[who].join(id, with: to)
        case 4: said += books[who].set(id, [.shown(in: to): .flag(true)])
        case 5:
          said += books[who].remove(id)
          #expect(books[who].reading().card(id) == nil, "seed \(seed)")
        case 6:
          said += books[who].separate(id)
          #expect(books[who].reading().same(as: id) == [id], "seed \(seed)")
        case 7:
          said += books[who].set(id, [.home: nil, Slot("印", "a"): nil])
          let now = books[who].reading()
          #expect(now.home(of: id) == nil && now.card(id)?[Slot("印", "a")] == nil, "seed \(seed)")
        default: said += books[who].set(id, [Slot("印", books[who].me): .text(to)])
        }
        let now = books[who].reading()
        for other in old.cards.keys where !ofTwo.contains(other) && now.cards[other] != nil {
          let home = old.home(of: other)
          guard home.map({ now.cards[$0] != nil }) ?? true else { continue }
          #expect(now.home(of: other) == home, "seed \(seed)")
        }
        if let heard = said.randomElement(using: &dice) {
          books[Int.random(in: 0..<3, using: &dice)].take(heard)
        }
      }
      for who in books.indices {
        for change in said.shuffled(using: &dice) { books[who].take(change) }
      }
      let now = books.map { $0.reading() }
      #expect(now[0].cards == now[1].cards && now[1].cards == now[2].cards, "seed \(seed)")
      var reached = Set(now[0].cards.keys.filter { now[0].home(of: $0) == nil })
      for top in reached { reached.formUnion(now[0].cards(in: top, deep: true).map(\.id)) }
      #expect(reached == Set(now[0].cards.keys), "seed \(seed)")
      for id in ids { #expect(now[0].home(of: id) == now[1].home(of: id), "seed \(seed)") }
    }
  }

  @Test func whatIsDiscardedLeavesNoWordBehind() throws {
    var book = Book(me: "a")
    book.set("旅", [.name: .text("旅")])
    book.set("宿", [.name: .text("ひみつの宿"), .home: .card("旅")])
    book.discard(["宿"])
    #expect(book.reading().cards.keys.sorted() == ["旅"])
    #expect(!String(decoding: try JSONEncoder().encode(book), as: UTF8.self).contains("宿"))
    book.set("宿", [.name: .text("別の宿")])
    #expect(book.reading().card("宿")?.values == [.name: .text("別の宿")])
  }
  @Test func whatOthersKnowOfIsNotDiscarded() {
    var (a, b) = (Book(me: "a"), Book(me: "b"))
    a.set("旅", [.name: .text("旅"), .person("b"): .flag(true)])
    a.set("宿", [.home: .card("旅")])
    a.set("店", [.name: .text("店")])
    a.take(b.set("店", [Slot("点"): .text("5")]))
    a.discard(["旅", "宿", "店", "ない"])
    #expect(a.reading().cards.keys.sorted() == ["宿", "店", "旅"])
  }
}

/// The same runs every time.
struct Dice: RandomNumberGenerator {
  var state: UInt64
  mutating func next() -> UInt64 {
    state &+= 0x9E37_79B9_7F4A_7C15
    var z = state
    z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
    z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
    return z ^ (z >> 31)
  }
}
