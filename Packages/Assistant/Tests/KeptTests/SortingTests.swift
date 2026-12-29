import Assistant
import Foundation
import Testing

@testable import Kept

struct SortingTests {
  private let wedding = UUID()

  @Test func aMemoWaitsForNothing() {
    var item = KeptItem(link: URL(string: "https://example.com/hall"), state: .waiting)
    item.sort(name: "見学の感想", Filed(project: wedding, kind: Filed.memo))
    #expect(item.state == .settled && item.text == "見学の感想" && item.finding == nil)
    #expect(item.filed?.kind == Filed.memo)
  }
  @Test func anythingElseIsStillRead() {
    var item = KeptItem(link: URL(string: "https://example.com/hall"), state: .waiting)
    item.sort(name: "川辺のホール", Filed(project: wedding, kind: "式場"))
    #expect(item.state == .waiting && item.finding?.name == "川辺のホール")
    #expect(item.text == nil && item.filed?.kind == "式場")
  }
  private func found(_ kind: SharedFinding.Kind = .other, name: String? = nil) -> SharedFinding {
    .init(kind: kind, name: name, summary: nil, places: [], starts: nil, ends: nil, hours: nil)
  }
  @Test func aMemoMadeWhileItWasReadStaysAsItWasWritten() {
    var item = KeptItem(text: "a", state: .waiting)
    item.sort(name: "見学の感想", Filed(project: wedding, kind: Filed.memo))
    let written = item
    item.learn(found(name: "ホール"), [], hadWords: true)
    #expect(item == written)
  }
  @Test func whatThePersonNamedWhileItWasReadKeepsTheName() {
    var item = KeptItem(text: "a", state: .waiting)
    item.take(.init(id: "", name: "見学"))
    item.learn(found(name: "ホール"), [], hadWords: true)
    #expect(item.name == "見学" && item.state == .settled)
  }
  @Test func whatWasFiledWhileItWasReadIsReadAgain() {
    var item = KeptItem(text: "a", state: .waiting, filed: Filed(project: wedding))
    item.learn(found(name: "ホール"), [], hadWords: true)
    #expect(item.state == .waiting && item.finding?.name == "ホール")
  }
  @Test func saysWhenNothingCouldBeTold() {
    func state(_ finding: SharedFinding, hadWords: Bool) -> KeptItem.State {
      var item = KeptItem(text: "a", state: .waiting)
      item.learn(finding, [], hadWords: hadWords)
      return item.state
    }
    #expect(state(found(name: "ホール"), hadWords: false) == .found)
    #expect(state(found(), hadWords: true) == .found && state(found(), hadWords: false) == .unread)
    #expect(state(found(.place), hadWords: true) == .unread)
  }
  @Test func keepsWhatIsKnownOfIt() {
    var item = KeptItem(
      state: .settled,
      finding: .init(
        kind: .place, name: "ホール", summary: "川のそば", places: [], starts: nil, ends: nil, hours: nil))
    item.sort(name: nil, Filed(project: wedding, kind: "式場"))
    #expect(item.finding?.summary == "川のそば" && item.finding?.name == "ホール")
    item.sort(name: "川辺のホール", Filed(project: wedding, kind: "式場"))
    #expect(item.finding?.summary == "川のそば" && item.finding?.kind == .place)
    #expect(item.finding?.name == "川辺のホール" && item.state == .settled)
  }
  @Test func aNewNameKeepsTheDays() {
    let start = "2027-01-10T10:00", end = "2027-01-10T11:00"
    var item = KeptItem(
      state: .settled,
      finding: .init(
        kind: .other, name: "見学", summary: nil, places: [], starts: start, ends: end, hours: nil))
    item.sort(name: "式場の見学", Filed(project: wedding, kind: "式場"))
    #expect(item.finding?.starts == start && item.finding?.ends == end)
  }
  @Test func aShopIsEnoughToHaveFoundThePlace() {
    var item = KeptItem(text: "a", state: .waiting)
    item.learn(found(.place), [.init(name: "ホール")], hadWords: true)
    #expect(item.shops.count == 1 && item.state == .found)
  }
}
