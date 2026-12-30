import Assistant
import Cards
import Foundation
import Testing
import Vault

@testable import Kept

struct LayingTests {
  private func read(_ json: String) throws -> CardEdits.Laying {
    guard
      case .lay(let laying) = try JSONDecoder().decode(CardEdits.Edit.self, from: Data(json.utf8))
    else { throw CocoaError(.coderInvalidValue) }
    return laying
  }

  @Test func laysWhatIsThereAndAValueByWhatItIsCalled() throws {
    let trip = Project(name: "旅行")
    var hotel = KeptItem(text: "見本の宿")
    hotel.filed = Filed(
      project: trip.id, kind: "宿",
      facts: [Fact(name: Filed.cost, text: "12000 JPY", source: .said)])
    let contents = try KeptFiles(items: [hotel], projects: ProjectsFile(projects: [trip]))
      .moved { _ in "そのほか" }
    let screen = LaidPart(id: UUID().uuidString, part: LaidPart.screen)
    let laying = try read(
      """
      {"does":"lay","id":"\(trip.id)","parts":[
        {"part":"value","card":"\(hotel.id)","label":"\(Filed.cost)","size":"large"},
        {"part":"album","size":"small"},{"id":"\(screen.id)","part":"screen","size":"medium"},
        {"part":"value","card":"\(hotel.id)","label":"無い","size":"large"},
        {"part":"wall","size":"large"}]}
      """)
    let laid = laying.laid(on: [screen, LaidPart(.album)], in: contents)
    #expect(laid.map(\.part) == ["value", "album", "screen"])
    #expect(laid.map(\.size) == ["large", "small", "medium"])
    let label = try #require(laid.first?.label)
    let card = try #require(contents.book.own(hotel.id.uuidString))
    #expect(card[Slot(label)] == .money(12000, currency: "JPY"))
  }
  @Test func theLastOneForAPocketHolds() throws {
    let one = try read(#"{"does":"lay","id":"A","parts":[]}"#)
    let other = try read(#"{"does":"lay","id":"A","parts":[{"part":"date","size":"small"}]}"#)
    var edits = CardEdits()
    #expect(edits.isEmpty)
    edits.take([.lay(one), .lay(other)])
    #expect(edits.layings == [other] && !edits.isEmpty)
    #expect(!edits.needsWord(seenIn: []) { _ in false })
  }
  @Test func tellsOfAPageOnlyWhatIsToldOfItsCards() {
    let trip = Project(name: "旅行")
    let carried = Carried([], ProjectsFile(projects: [trip]), NotebooksFile(), [], [], me: "a")
    var telling = Telling(carried, [], permits: Permits { _ in true })
    let value = LaidPart(id: "v", card: "hidden", label: "l", part: LaidPart.value)
    telling.tell([trip.id.uuidString], shows: [value, LaidPart(.date)], more: [.map]) { _ in "費用" }
    telling.tell(["hidden"], shows: [LaidPart(.date)], more: []) { _ in nil }
    #expect(telling.layouts.map(\.ids) == [[trip.id.uuidString]])
    #expect(telling.layouts.first?.parts.map(\.id) == ["v", "date"])
    #expect(telling.layouts.first?.more == ["map"])
    #expect(!telling.given.contains("hidden") && !telling.given.contains("費用"))
  }
}
