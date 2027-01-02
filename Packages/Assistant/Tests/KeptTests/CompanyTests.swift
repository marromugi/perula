import Foundation
import Testing

@testable import Kept

/// Who is called in a conversation with others, and what may be told there.
struct CompanyTests {
  @Test(arguments: [
    ("テルラ", "@テルラ どこがいい？", true), ("テルラ", "ねえ＠ﾃﾙﾗ、どう", true),
    ("テルラ", "@テルラさんお願い", true), ("テルラ", "テルラに聞いてみよう", false),
    ("Perula", "hey @perula?", true), ("perula", "@perulas", false),
    ("perula", "a@perula.example", false), ("perula", "a@perula.example @perula", true),
    ("perula", "", false),
  ])
  func isCalledByItsNameAfterAMark(_ name: String, _ said: String, _ isCalled: Bool) throws {
    #expect(try #require(AgentName(name)).isCalled(in: said) == isCalled)
  }

  @Test func takesOnlyANameItCanBeCalledBy() {
    #expect(AgentName(" テルラ\n")?.words == "テルラ" && AgentName.usual.words == "perula")
    #expect(AgentName(String(repeating: "あ", count: 12)) != nil)
    for name in ["", " ", "…", "@a", "a＠", "a\nb", String(repeating: "あ", count: 13)] {
      #expect(AgentName(name) == nil, "\(name)")
    }
  }

  private let trip = UUID(), alone = UUID(), book = UUID()
  private func item(_ home: UUID?, _ words: String? = nil, shop: UUID? = nil) -> KeptItem {
    var item = KeptItem(text: words ?? "名前", filed: home.map { Filed(project: $0) })
    item.shops = shop.map { [.init(id: $0, name: "麺屋", isSure: true)] } ?? []
    return item
  }

  @Test func aMemoIsCommonOnceAllOfThemWereToldOfIt() {
    let id = UUID()
    var file = TogetherFile(companions: [])
    for who in ["yuki", "ao"] {
      var space = SharedProject(
        id: who, companion: who, project: trip, isMade: true, isHosted: true)
      _ = space.replica.set("item:\(id)", ["piece.1": "0|text|a"])
      if who == "yuki" { _ = space.replica.set("item:\(id)", ["piece.2": "1|text|b"]) }
      file.spaces.append(space)
    }
    let isTold = { file.isTold($0, on: id, in: $1, to: $2) }
    #expect(isTold("1", trip, ["yuki", "ao"]) && isTold("2", trip, ["yuki"]))
    #expect(!isTold("2", trip, ["yuki", "ao"]) && !isTold("3", trip, ["yuki"]))
    #expect(!isTold("1", alone, ["yuki"]) && !isTold("1", trip, []))
    file.spaces[0].isEnded = true
    #expect(!isTold("1", trip, ["yuki"]))
  }

  @Test func onlyWhatAllOfThemSeeIsCommon() {
    let shop = UUID()
    let seen = item(trip, shop: shop), hidden = item(trip), forOne = item(alone), loose = item(nil)
    let entry = Entry(notebook: book, values: [:])
    let plan = Arrival(title: "予約", starts: .now, kept: seen.id, project: trip)
    let about = Arrival(title: "秘密", starts: .now, kept: hidden.id, project: trip)
    var file = TogetherFile(companions: [
      Companion(id: "yuki", name: "ゆき"), Companion(id: "ao", name: "あお"),
    ])
    let both: [Companion.ID: Access] = ["yuki": .edit, "ao": .view]
    for id in [trip, book] {
      _ = file.publish(
        id, called: "旅行", isBook: id == book, to: Wish(.some, people: both, isAll: true),
        things: [seen.id, hidden.id])
    }
    _ = file.publish(
      alone, called: "式", isBook: false, to: Wish(.some, people: ["ao": .view], isAll: true),
      things: [forOne.id])
    file.hide(hidden.id, true, in: trip)
    let cards = { (people: Set<Companion.ID>) in
      file.cards(
        seenBy: people, items: [seen, hidden, forOne, loose], entries: [entry],
        arrivals: [plan, about])
    }
    let common = Set([trip, book, seen.id, shop, entry.id, plan.id].map(\.uuidString))
    #expect(cards(["yuki", "ao"]) == common && cards(["yuki"]) == common)
    #expect(cards(["ao"]) == common.union([alone, forOne.id].map(\.uuidString)))
    #expect(cards([]).isEmpty && cards(["ken"]).isEmpty && cards(["ao", "ken"]).isEmpty)
  }
}
