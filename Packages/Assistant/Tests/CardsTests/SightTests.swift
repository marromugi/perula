import Foundation
import Testing
import Together

@testable import Cards

/// Two people. "私だけ" is a note for one of them, "二人" one that both see.
struct Sight {
  private var mine = Book(me: "a")
  private let memo = Slot("メモ")
  private var told: [Change] { mine.told(to: "b") }
  private var toldOfMe: Bool { told.description.contains("ひみつ") }

  init() {
    mine.set("ひみつの店", [.name: .text("ひみつの店")])
    mine.set("二人", [.name: .text("二人"), .person("b"): .flag(true)])
    mine.set("旅", [.name: .text("旅"), .home: .card("二人")])
    mine.set("ひみつの箱", [.name: .text("ひみつの箱")])
    mine.set("ひみつの店", [.home: .card("ひみつの箱")])
  }

  @Test func onlyWhatIsInTheNoteIsTold() {
    #expect(Set(told.map(\.item)) == ["二人", "旅"])
    var theirs = Book(me: "b")
    theirs.take(told)
    #expect(theirs.reading().cards(in: "二人").map(\.name) == ["旅"])
    #expect(theirs.reading().others("旅") == ["a"] && mine.reading().others("旅") == ["b"])
  }
  @Test mutating func aNoteOfMyOwnThatASharedCardIsShownInIsNotTold() {
    mine.set("旅", [.shown(in: "ひみつの箱"): .flag(true), Slot("について"): .card("ひみつの店")])
    #expect(mine.reading().cards(in: "ひみつの箱").map(\.id).contains("旅") && !toldOfMe)
  }
  @Test mutating func theyHearThatASharedCardIsGoneAndNoMoreOfIt() {
    var theirs = Book(me: "b")
    theirs.take(told)
    mine.set("旅", [memo: .text("ひみつ")])
    mine.remove("旅")
    mine.remove("ひみつの店")
    theirs.take(told)
    #expect(theirs.reading().card("旅") == nil && theirs.reading().card("二人") != nil && !toldOfMe)
  }
  @Test mutating func whoeverIsShownACardKnowsThatTheOtherSeesIt() {
    var theirs = Book(me: "b")
    theirs.take(told)
    theirs.set("相手の店", [.name: .text("店")])
    #expect(theirs.fill("旅", [memo: .text("x")], from: ["相手の店"]).isEmpty)
    #expect(!theirs.set("旅", [memo: .text("y")]).isEmpty)
    #expect(theirs.told(to: "a").description.contains("text|y"))
  }
  @Test mutating func whatIsNoLongerShownIsNoLongerTold() {
    mine.set("二人", [.person("b"): .flag(false)])
    #expect(mine.reading().others("旅") == [] && told.isEmpty)
  }
  @Test mutating func howAWordIsKnownTellsOfNoPrivateCard() {
    let (link, kept) = (Slot("について"), Slot("相手", "ひみつの店"))
    mine.set(
      "旅",
      [
        link: .card("ひみつの店"), .source(of: link): .text("ひみつの出どころ"),
        kept: .text("x"), .source(of: kept): .text("y"),
        memo: .text("晴れ"), .source(of: memo): .card("ひみつの箱"),
      ])
    #expect(!toldOfMe)
    mine.set("旅", [kept: nil, .source(of: kept): nil, link: nil])
    #expect(!toldOfMe && !told.description.contains("text|y"))
    mine.set("旅", [.source(of: memo): .text("予報")])
    #expect(told.description.contains("予報"))
    mine.set("旅", [memo: nil, .source(of: memo): nil])
    #expect(told.contains { $0.fields.contains { $0.key == "source#メモ" && $0.value == nil } })
  }
  @Test mutating func whomItIsForSaidInANewerWayHidesIt() {
    mine.set("贈り物", [.name: .text("ひみつ"), .home: .card("二人"), .onlyFor: .unknown("people|a")])
    #expect(!toldOfMe)
  }
  @Test mutating func anAgentBringsNothingBeforeMorePeopleInARoundaboutWay() {
    mine.set("ひみつの店", [.home: .card("新しい箱")])
    #expect(mine.fill("新しい箱", [.home: .card("二人")]).isEmpty)
    #expect(mine.fill("ひみつの箱", [.home: .unknown("card|二人")]).isEmpty)
    // Each was put in the other on another iPhone, and only one of the two is so.
    for (id, home, count) in [("A", "B", 90), ("B", "A", 91)] {
      mine.take(
        Change(
          item: id, fields: ["%agent#c#home": "0||card|\(home)"],
          stamp: .init(count: count, by: "c"),
          at: .now))
    }
    mine.set("C", [.name: .text("C")])
    #expect(mine.fill("A", [.home: .card("C")]).isEmpty && mine.reading().home(of: "A") == "B")
    mine.set("A", [.person("b"): .flag(true)])
    #expect(mine.reading().others("B") == [])
    #expect(mine.fill("A", [.home: .card("C")]).isEmpty && mine.reading().others("B") == [])
  }
  @Test mutating func anAgentIsNotToldOfAPrivateCardByAPointer() {
    mine.set("旅", [Slot("について"): .card("ひみつの店")])
    mine.set("旅2", [.name: .text("旅2"), .home: .card("二人")])
    mine.join("旅2", with: "旅")
    let seen = mine.reading().inSight(of: "旅2")
    #expect(Set(seen.cards.keys) == ["二人", "旅"] && seen.card("旅")?["について"] == nil)
  }
  @Test mutating func oneCardInASharedNoteCanBeForMeAlone() {
    mine.set("贈り物", [.name: .text("ひみつ"), .home: .card("二人"), .onlyFor: .text("a")])
    #expect(!toldOfMe && mine.reading().cards(in: "二人").count == 2)
  }
  @Test mutating func aNoteInsideCanBeShownToOneMoreWithoutTheOneAroundIt() {
    mine.set("旅", [.person("c"): .flag(true)])
    #expect(mine.reading().others("旅") == ["b", "c"] && mine.reading().others("二人") == ["b"])
    #expect(mine.told(to: "c").map(\.item).allSatisfy { $0 == "旅" })
    #expect(!mine.told(to: "c").description.contains("二人"))
  }
  @Test mutating func whatWasReadInPrivateIsNotWrittenWhereOthersSee() {
    #expect(mine.fill("旅", [memo: .text("ひみつ")], from: ["ひみつの店"]).isEmpty)
    #expect(mine.fill("新しい店", [.home: .card("二人")], from: ["ひみつの店"]).isEmpty)
    #expect(!mine.fill("旅", [memo: .text("晴れ")], from: ["二人"]).isEmpty)
    #expect(!mine.fill("ひみつの店", [memo: .text("旅の近く")], from: ["旅"]).isEmpty)
    #expect(!toldOfMe)
  }
  @Test mutating func anAgentBringsNothingBeforeMorePeople() {
    #expect(mine.fill("ひみつの店", [.home: .card("二人")]).isEmpty)
    mine.fill("旅", [.person("c"): .flag(true)])
    #expect(mine.reading().others("旅") == ["b"] && !toldOfMe)
  }
  @Test func anAgentThatWorksOnASharedCardIsGivenNothingPrivate() {
    #expect(Set(mine.reading().inSight(of: "旅").cards.keys) == ["二人", "旅"])
    #expect(mine.reading().inSight(of: "ひみつの店").cards.count == 4)
  }
  @Test mutating func aPrivateCardIsNotJoinedWithASharedOne() {
    #expect(mine.join("ひみつの店", with: "旅").isEmpty)
    mine.set("ひみつの店", [.home: .card("二人")])
    #expect(!mine.join("ひみつの店", with: "旅").isEmpty)
    mine.set("旅", [.home: nil])
    #expect(mine.reading().cards["ひみつの店"] == nil && told.map(\.item) == ["二人"])
  }

  /// The same is done twice, with other private words each time and some of them left out. If the other is told the
  /// same both times, nothing private is in it, however it might have come there.
  @Test func whatIsToldIsTheSameWhateverIsPrivate() {
    var filled = 0
    for seed in 0..<600 as Range<UInt64> {
      let one = Self.told(seed, secret: "ひみつ", isWhole: true)
      let two = Self.told(seed, secret: "別のこと", isWhole: false)
      #expect(one.told == two.told, "seed \(seed)")
      filled += one.filled
    }
    #expect(filled > 300)
  }

  private static func told(
    _ seed: UInt64, secret: String, isWhole: Bool
  ) -> (told: [String: [String: String]], filled: Int) {
    var dice = Dice(state: seed)
    var book = Book(me: "a")
    var filled = 0
    let (hidden, open) = (["p1", "p2", "箱"], ["s1", "s2", "二人"])
    for id in hidden + open { book.set(id, [.name: .text(hidden.contains(id) ? secret + id : id)]) }
    book.set("二人", [.person("b"): .flag(true)])
    for id in ["s1", "s2"] { book.set(id, [.home: .card("二人")]) }
    for id in ["p1", "p2"] { book.set(id, [.home: .card("箱")]) }
    // It is seen by the other at times, and never has a private word on it.
    book.set("x", [.name: .text("x")])
    for turn in 0..<14 {
      let p = hidden.randomElement(using: &dice) ?? "p1",
        s = open.randomElement(using: &dice) ?? "s1"
      let (either, all) = (Bool.random(using: &dice), hidden + open)
      let any = all.randomElement(using: &dice) ?? "s1"
      let slot = [Slot("一"), Slot("二")].randomElement(using: &dice) ?? Slot("一")
      switch Int.random(in: 0..<10, using: &dice) {
      case 0: if isWhole || either { book.set(p, [slot: .text("\(secret)\(turn)")]) }
      case 1: book.set(s, [slot: .text("\(turn)")])
      case 2: book.set(s, [.shown(in: "箱"): .flag(true)])
      case 3: book.set(s, [Slot("相手"): .card(p)])
      case 4: book.set(p, [Slot("相手"): .card(s)])
      case 5: book.join(p, with: s)
      case 6: book.set("x", [.home: either ? .card("二人") : .card("箱")])
      case 7: book.fill(p, [.home: .card("二人"), .person("b"): .flag(true)])
      case 8:
        // An agent that read whatever it liked is stopped.
        let read = book.reading().cards.values.map(\.values.description.count).reduce(0, +)
        book.fill(s, [slot: .text("\(secret)\(read)")], from: [p, any])
      default:
        // One that was given what all can see says what it read.
        let seen = book.reading().inSight(of: any)
        let words = seen.cards.keys.sorted().map { id in
          "\(id)\(seen.cards[id]?.values.map { "\($0.key.written)=\($0.value.written)" }.sorted() ?? [])"
        }.joined()
        if !book.fill(any, [Slot("要約"): .text(String(words.hash))], from: seen.cards.keys.sorted())
          .isEmpty,
          open.contains(any)
        {
          filled += 1
        }
      }
    }
    var told: [String: [String: String]] = [:]
    for change in book.told(to: "b") {
      for (field, text) in change.fields {
        // How many changes came before is in the basis, as it is in the stamp.
        let (slot, value) = Words.about(field, text)
        told[change.item, default: [:]][field] = "\(slot.written) \(value?.written ?? "")"
      }
    }
    return (told, filled)
  }
}
