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
  ]) func comesBackTheSame(_ value: Value) { #expect(Value(written: value.written) == value) }

  @Test(arguments: [
    "", "text", "number|12abc|", "money|10|", "day|28.12.", "moment|2026-12-28|", "flag|2", "card|",
    "instant|nan", "place|35|", "picture|",
  ]) func whatCannotBeReadIsKeptAsItIs(_ written: String) {
    #expect(Value(written: written) == .unknown(written))
    #expect(Value(written: written).written == written)
  }
  @Test func aSlotComesBackTheSame() {
    for slot in [Slot.name, .shown(in: "n"), Slot("点", "a#b"), Slot("a#b%23", "c")] {
      #expect(Slot(written: slot.written) == slot)
    }
  }
}

struct Apart {
  private var (a, b) = (Book(me: "a"), Book(me: "b"))

  /// Both change the same thing while they can't hear each other, and hear of it after.
  private mutating func both(
    _ first: (inout Book) -> [Change?], _ second: (inout Book) -> [Change?]
  ) {
    let (one, two) = (first(&a), second(&b))
    for change in one.compactMap(\.self) { b.take(change) }
    for change in two.compactMap(\.self) { a.take(change) }
  }
  private mutating func begin(_ names: String...) {
    for name in names { if let new = a.set(name, [.name: .text(name)]) { b.take(new) } }
  }

  @Test mutating func whatBothAddToOneListStays() {
    begin("空")
    both(
      { [$0.set("空", [Slot("苦手", "1"): .text("そば")])] },
      { [$0.set("空", [Slot("苦手", "2"): .text("えび")])] })
    #expect(a.reading().card("空")?.all("苦手") == ["1": .text("そば"), "2": .text("えび")])
    #expect(a.reading().cards == b.reading().cards)
  }
  @Test mutating func oneRenamesAColumnWhileTheOtherTakesItOff() {
    begin("本")
    let column = Column(id: "c", name: "評価", type: "number")
    if let new = a.set(column, in: "本") { b.take(new) }
    both(
      { [$0.set(Column(id: "c", name: "点", type: "number"), in: "本")] },
      { [$0.set(Column(id: "c", name: "評価", type: "number", isHidden: true), in: "本")] })
    let both = Column(id: "c", name: "点", type: "number", isHidden: true)
    #expect(a.reading().columns(in: "本") == [both] && b.reading().columns(in: "本") == [both])
  }
  @Test mutating func notesPutInEachOtherCanStillBeOpened() {
    begin("春", "夏")
    both({ [$0.set("春", [.home: .card("夏")])] }, { [$0.set("夏", [.home: .card("春")])] })
    let (mine, theirs) = (a.reading(), b.reading())
    #expect(["春", "夏"].filter { mine.home(of: $0) == nil }.count == 1)
    #expect(["春", "夏"].allSatisfy { mine.home(of: $0) == theirs.home(of: $0) })
  }
  @Test mutating func cardsSaidToBeTheSameBothWaysAreOne() {
    begin("店1", "店2")
    both({ [$0.set("店1", [.same: .card("店2")])] }, { [$0.set("店2", [.same: .card("店1")])] })
    #expect(a.reading().cards.count == 1 && a.reading().cards == b.reading().cards)
  }
  @Test mutating func whatIsPutInANoteThatIsTakenAwayIsNotLost() {
    begin("箱", "鍋")
    both({ [$0.remove("箱")] }, { [$0.set("鍋", [.home: .card("箱")])] })
    #expect(a.reading().card("鍋") != nil && a.reading().home(of: "鍋") == nil)
  }
  @Test mutating func aNewerVersionsValueIsToldOnAsItCame() throws {
    begin("曲")
    let told = a.set("曲", [Slot("調"): .unknown("tune|la")])
    let change = try #require(told)
    #expect(change.fields == ["調": "tune|la"])
    b.take(change)
    #expect(b.reading().card("曲")?["調"] == .unknown("tune|la"))
  }
}

struct AnyOrder {
  private struct Dice: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
      state &+= 0x9E37_79B9_7F4A_7C15
      var z = state
      z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
      z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
      return z ^ (z >> 31)
    }
  }

  /// Three iPhones move, join, take away and write at random, and hear of each other in any order.
  @Test func threeEndUpWithTheSameAndEveryCardIsReached() {
    for seed in 0..<2000 as Range<UInt64> {
      var dice = Dice(state: seed)
      var books = ["a", "b", "c"].map { Book(me: $0) }
      let ids = ["1", "2", "3", "4", "5"]
      var said: [Change] = []
      for _ in 0..<16 {
        let who = Int.random(in: 0..<3, using: &dice)
        let id = ids.randomElement(using: &dice) ?? "1", to = ids.randomElement(using: &dice) ?? "2"
        let change =
          switch Int.random(in: 0..<8, using: &dice) {
          case 0, 1, 2: books[who].set(id, [.name: .text(id), .home: .card(to)])
          case 3: books[who].set(id, [.same: .card(to)])
          case 4: books[who].set(id, [.shown(in: to): .flag(true)])
          case 5: books[who].remove(id)
          default: books[who].set(id, [Slot("印", books[who].me): .text(to)])
          }
        if let change { said.append(change) }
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
}
