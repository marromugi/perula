import Foundation
import Testing
import Together

@testable import Cards

/// Two people with an agent each, that works when nobody looks.
struct ByThemselves {
  private var (a, b) = (Book(me: "a"), Book(me: "b"))
  private let day = Slot("日付")
  private let kind = Slot("分類")
  init() { b.take(a.set("旅", [.name: .text("旅")])) }

  private mutating func meet(_ mine: [Change], _ theirs: [Change]) {
    b.take(mine)
    a.take(theirs)
    #expect(a.reading().cards == b.reading().cards)
  }

  @Test mutating func aPersonsWordStandsEvenWhenTheAgentsIsLater() {
    let said = a.set("旅", [kind: .text("仕事")])
    let other = b.set("別", [.name: .text("時計を進める")])
    let filled = b.fill("旅", [kind: .text("遊び"), day: .day("2026-07-18")])
    meet(said, other + filled)
    #expect(a.reading().card("旅")?[kind] == .text("仕事"))
    #expect(a.reading().card("旅")?[day] == .day("2026-07-18"))
  }
  @Test mutating func whatAPersonEmptiedOrTookAwayDoesNotComeBack() {
    let id = Book.id(of: "水やり", on: "2026-07-15")
    meet(a.fill(id, [.name: .text("水やり"), kind: .text("家")]), [])
    meet(a.set(id, [kind: nil]), b.fill(id, [kind: .text("庭")]))
    #expect(a.reading().card(id)?.name == "水やり" && a.reading().card(id)?[kind] == nil)
    meet(a.fill(id, [.name: .text("水やり"), day: .day("2026-07-15")]), b.remove(id))
    #expect(a.reading().card(id) == nil)
  }
  @Test mutating func bothAgentsPutInOneChore() {
    let id = Book.id(of: "水やり", on: "2026-07-15")
    meet(a.fill(id, [.name: .text("水やり")]), b.fill(id, [.name: .text("水やり")]))
    #expect(a.reading().cards.count == 2)
  }
  @Test mutating func theAgentThatKnewMoreIsRight() {
    let old = a.fill("旅", [kind: .text("夏")], from: ["旅"])
    let said = b.set("旅", [day: .day("2026-12-30")])
    let new = b.fill("旅", [kind: .text("冬")], from: ["旅"])
    // The other's agent was slow, and wrote last without having heard.
    let other = ["一", "二"].flatMap { a.set("別", [.name: .text($0)]) }
    let late = a.fill("旅", [kind: .text("真夏")], from: ["旅"])
    meet(old + other + late, said + new)
    #expect(a.reading().card("旅")?[kind] == .text("冬"))
  }
  @Test mutating func nothingIsWrittenOnWhatHasChangedMeanwhile() throws {
    a.set("卵", [.home: .card("旅"), Slot("数"): .number(10, unit: nil)])
    let seen = a.reading()
    a.set("卵", [Slot("数"): .number(7, unit: nil)])
    let late = a.set(
      [("卵", [Slot("数"): .number(16, unit: nil)])], ifStill: ["旅"], in: seen)
    #expect(late == nil && a.reading().card("卵")?["数"] == .number(7, unit: nil))
    let one = a.reading()
    a.set("旅", [day: .day("2026-08-01")])
    #expect(a.set([("卵", [kind: .text("x")])], ifStill: ["旅"], in: one) == nil)
    let again = a.set(
      [("卵", [Slot("数"): .number(13, unit: nil)])], ifStill: ["旅"], in: a.reading())
    #expect(again != nil && a.reading().card("卵")?["数"] == .number(13, unit: nil))
  }
  @Test mutating func anAgentCanTellAPersonsChangeFromAnAgents() {
    let said = a.set("旅", [day: .day("2026-08-01")]).map(\.isByAgent)
    let filled = a.fill("旅", [kind: .text("夏")]).map(\.isByAgent)
    #expect(said == [false] && filled == [true])
  }
  @Test mutating func anAgentFilesACardAndThePersonMovesIt() {
    a.set("店", [.name: .text("店")])
    a.fill("店", [.home: .card("旅")])
    #expect(a.reading().home(of: "店") == "旅")
    a.set("店", [.home: nil])
    a.fill("店", [.home: .card("旅"), kind: .text("カフェ")])
    #expect(a.reading().home(of: "店") == nil && a.reading().card("店")?[kind] == .text("カフェ"))
  }
  @Test mutating func whatAPersonSaidOfEitherOfTwoThatAreTheSameStands() {
    for id in ["店1", "店2"] { a.set(id, [.name: .text(id)]) }
    a.fill("店1", [kind: .text("カフェ")])
    a.set("店2", [kind: .text("食堂")])
    a.join("店2", with: "店1")
    #expect(a.reading().card("店1")?[kind] == .text("食堂"))
  }
  @Test mutating func whatAPersonEmptiedOnEitherOfTwoThatAreTheSameStaysEmpty() {
    for id in ["店1", "店2"] {
      a.set(id, [.name: .text(id), kind: .text("x")])
      a.set(id, [kind: nil])
    }
    a.set("店3", [.name: .text("店3")])
    #expect(!a.fill("店3", [kind: .text("カフェ")]).isEmpty)
    var other = a
    a.join("店3", with: "店1")
    other.join("店1", with: "店3")
    a.fill("店3", [kind: .text("食堂")])
    #expect(a.reading().card("店1")?[kind] == nil && other.reading().card("店3")?[kind] == nil)
  }
  @Test mutating func whereAPersonPutOneOfTwoThatAreTheSameStands() {
    for id in ["N1", "N2", "店1", "店2"] { a.set(id, [.name: .text(id)]) }
    a.set("店1", [.home: .card("N1")])
    var other = a
    a.join("店2", with: "店1")
    a.fill("店2", [.home: .card("N2")])
    other.fill("店2", [.home: .card("N2")])
    other.join("店2", with: "店1")
    #expect(a.reading().home(of: "店1") == "N1" && other.reading().home(of: "店1") == "N1")
  }
  @Test mutating func theGuessOnTheCardThatStaysIsKept() {
    for id in ["店1", "店2"] {
      a.set(id, [.name: .text(id)])
      a.fill(id, [kind: .text(id)])
    }
    a.join("店2", with: "店1")
    #expect(a.reading().card("店1")?[kind] == .text("店1") && a.reading().card("店1")?[.same] == nil)
  }
  @Test mutating func whatAnAgentWorkedFromIsAllThatPeopleSaidOfIt() {
    for id in ["店1", "店2", "店3"] { a.set(id, [.name: .text(id)]) }
    a.join("店2", with: "店1")
    a.set("店2", [day: .day("2026-07-18")])
    a.fill("店3", [kind: .text("x")])
    #expect(
      a.fill("旅", [kind: .text("夏")], from: ["店3", "店2", "旅"]).map(\.fields)
        == [["%agent#a#分類": "6|a|text|夏"]])
  }
  @Test mutating func anAgentDoesNotPutACardInItselfOrMoveAnother() {
    a.fill("B", [.home: .card("旅")])
    a.fill("A", [.home: .card("B")])
    #expect(a.fill("B", [.home: .card("A")]).isEmpty && a.reading().home(of: "B") == "旅")
    a.set("春", [.name: .text("春")])
    b.take(a.set("夏", [.name: .text("夏")]))
    let mine = a.set("春", [.home: .card("夏")])
    b.take(b.set("夏", [.home: .card("春")]))
    a.take(b.fill("夏", [.home: .card("春")]))
    #expect(!mine.isEmpty && a.reading().home(of: "春") == "夏")
  }
  @Test mutating func anAgentCanMakeANoteThatCardsAlreadyWaitFor() {
    a.set("店", [.home: .card("新しい箱")])
    #expect(!a.fill("新しい箱", [.name: .text("箱")]).isEmpty)
    #expect(a.reading().home(of: "店") == "新しい箱")
  }
  @Test mutating func takingAwayANoteDoesNotMakeAnAgentsWordAPersons() {
    a.set("店", [.name: .text("店")])
    a.fill("店", [.home: .card("旅")])
    #expect(a.remove("旅").map(\.item) == ["旅"])
  }
  @Test mutating func anAgentDoesNotSayThatTwoAreTheSameNorWriteOnWhatIsGone() {
    a.set("店", [.name: .text("店")])
    #expect(a.fill("店", [.same: .card("旅")]).isEmpty && a.reading().cards.count == 2)
    a.remove("店")
    #expect(a.fill("店", [kind: .text("カフェ")]).isEmpty)
  }
  @Test func aChangeWithAPersonsWordInItIsAPersons() {
    let words = ["%agent#a#x": "1|a|flag|1", "x": "flag|1"]
    #expect(!Change(item: "1", fields: words, stamp: .init(count: 1, by: "a"), at: .now).isByAgent)
  }

  @Test func whateverTheyDoWhenNobodyLooks() {
    for seed in 0..<2000 as Range<UInt64> {
      var dice = Dice(state: seed)
      var books = [Book(me: "a"), Book(me: "b")]
      let ids = ["1", "2", "3"], slots = [Slot("一"), Slot("二"), .home]
      for change in ids.flatMap({ books[0].set($0, [.name: .text($0)]) }) { books[1].take(change) }
      var said: [Change] = []
      var spoken: [String: (Stamp, Value?)] = [:]
      for turn in 0..<14 {
        let who = Int.random(in: 0..<2, using: &dice)
        let id = ids.randomElement(using: &dice) ?? "1",
          slot = slots.randomElement(using: &dice) ?? .home
        let to = ids.randomElement(using: &dice) ?? "1"
        let value: Value = slot == .home ? .card(to) : .text("\(turn)")
        switch Int.random(in: 0..<6, using: &dice) {
        case 0, 1:
          let changes = books[who].set(id, [slot: value])
          said += changes
        case 2: said += books[who].set(id, [slot: nil])
        case 3 where Int.random(in: 0..<3, using: &dice) == 0: said += books[who].remove(id)
        default: said += books[who].fill(id, [slot: value], from: [to])
        }
        for change in said where !change.isByAgent {
          for (field, text) in change.fields where change.item != "" {
            let key = "\(change.item) \(field)"
            if let old = spoken[key], old.0 >= change.stamp { continue }
            let word = text.flatMap { $0 }
            spoken[key] = (change.stamp, word == Words.empty ? nil : word.map(Value.init(written:)))
          }
        }
        if let heard = said.randomElement(using: &dice) {
          books[Int.random(in: 0..<2, using: &dice)].take(heard)
        }
      }
      for who in 0..<2 { for change in said.shuffled(using: &dice) { books[who].take(change) } }
      let now = books.map { $0.reading() }
      #expect(now[0].cards == now[1].cards, "seed \(seed)")
      for id in ids {
        #expect(now[0].home(of: id) == now[1].home(of: id), "seed \(seed)")
        let isGone = spoken["\(id) \(Replica.gone)"] != nil
        #expect((now[0].card(id) == nil) == isGone, "seed \(seed)")
        guard !isGone else { continue }
        for slot in slots {
          guard let (_, value) = spoken["\(id) \(slot.written)"] else { continue }
          #expect(now[0].card(id)?[slot] == value, "seed \(seed)")
        }
      }
    }
  }
}
