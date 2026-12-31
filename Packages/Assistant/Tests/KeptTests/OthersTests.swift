import Cards
import Foundation
import Testing
import Vault

@testable import Kept

/// A thing with three shops and an article that shows two other things.
struct OthersTests {
  private let trip = Project(name: "旅行")
  private var link: KeptItem
  private let inn = KeptItem(text: "宿"), hall = KeptItem(text: "ホール")
  private var cupboard: Cupboard

  init() throws {
    link = KeptItem(
      link: URL(string: "https://example.com"), state: .found,
      shops: ["甲", "乙", "丙"].map { .init(name: $0, station: "見本駅", isSure: true) },
      filed: Filed(project: trip.id, kind: "店"))
    // One of the two is where the person is going.
    let plan = Arrival(title: "ホールへ", cue: .undecided, kept: hall.id)
    let files = KeptFiles(
      items: [link, inn, hall], projects: ProjectsFile(projects: [trip]), arrivals: [plan])
    let group = { (_: KeptItem, _: [String: String]) in "そのほか" }
    cupboard = try Cupboard(files.moved { group($0, [:]) }, group: group)
    let card = try #require(cupboard.contents.book.own(link.id.uuidString))
    let article = Article([.init(.card(inn.id.uuidString)), .init(.card(hall.id.uuidString))])
    _ = try cupboard.apply(article.edits(on: card))
  }
  private func others(of items: [KeptItem]) -> Others {
    Others(of: Set(items.map(\.id.uuidString)), cupboard.files, cupboard.contents) {
      $0.name ?? ""
    }
  }
  private func removal(withOthers: Bool) -> [CardEdit] {
    others(of: [link]).removal(
      of: [link.id.uuidString], withOthers: withOthers, cupboard.files, cupboard.contents)
  }

  @Test func whatSomethingElsePointsToIsHeld() {
    #expect(others(of: [link]).names == ["甲", "乙", "丙", "宿"])
    #expect(others(of: [link]).held == ["ホール"])
    #expect(others(of: [link, inn]).names == ["甲", "乙", "丙"])
    #expect(others(of: [inn]).all.isEmpty)
  }
  @Test mutating func allGoButTheOneThatIsHeld() throws {
    let before = cupboard.files
    let done = try cupboard.apply(removal(withOthers: true)).done
    #expect(cupboard.files.items.map(\.id) == [hall.id])
    let cards = cupboard.contents.book.reading().cards.values
    #expect(!cards.contains { $0[OwnSlot.was] == Was.shop.value })
    _ = try cupboard.undo(done)
    #expect(cupboard.files.different(from: before) == [])
  }
  @Test mutating func theShopsStayAsThingsOfTheirOwn() throws {
    let before = cupboard.files
    let done = try cupboard.apply(removal(withOthers: false)).done
    let new = cupboard.files.items.filter { $0.id != inn.id && $0.id != hall.id }
    #expect(new.count == 3 && Set(new.map(\.id)) == Set(link.shops.map(\.id)))
    for item in new {
      #expect(item.shops.count == 1 && item.shops[0].station == "見本駅")
      #expect(item.name == item.shops[0].name && item.state == .found)
      #expect(item.filed?.project == trip.id && item.filed?.kind == "店")
    }
    // They can be changed like any other.
    var next = cupboard
    var files = next.files
    let index = try #require(files.items.firstIndex { $0.id == new[0].id })
    files.items[index].note = "予約する"
    _ = try next.change(to: files)
    #expect(try KeptFiles(next.contents).different(from: files) == [])
    _ = try cupboard.undo(done)
    #expect(cupboard.files.different(from: before) == [])
  }
  /// The same when it is asked for in a talk.
  @Test mutating func aScriptTakesNoOtherUnasked() throws {
    var edits = CardEdits()
    let json = #"{"does":"remove","kind":"もの","id":"\#(link.id)"}"#
    edits.take([try JSONDecoder().decode(CardEdits.Edit.self, from: Data(json.utf8))])
    let work = Reworking(edits, cupboard.files, cupboard.contents)
    #expect(work.others { $0.name ?? "" } == others(of: [link]))
    var other = cupboard
    _ = try cupboard.apply(work.edits())
    #expect(cupboard.files.items.count == 5)
    _ = try other.apply(work.edits(withOthers: true))
    #expect(other.files.items.count == 1)
  }
}
