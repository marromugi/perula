import Foundation
import Testing

@testable import Kept

struct CalendarChoiceTests {
  private let home = CalendarChoice.Name(id: "1", title: "Home", account: "iCloud")
  private let work = CalendarChoice.Name(id: "2", title: "Work", account: "Google")
  private let days = CalendarChoice.Name(id: "3", title: "Holidays", account: "Google")
  private var all: [CalendarChoice.Name] { [home, work, days] }

  @Test func looksAtAllAndLeavesTheTargetToTheIPhoneAtFirst() {
    let choice = CalendarChoice()
    #expect(choice.hiddenIDs(among: all, target: "1") == [])
    #expect(choice.target(among: all) == nil)
  }

  @Test func hidesAndShowsAgain() {
    var choice = CalendarChoice()
    choice.show(work, false, among: all)
    choice.show(days, false, among: all)
    choice.show(work, false, among: all)
    #expect(choice.hiddenIDs(among: all, target: nil) == ["2", "3"])
    choice.show(work, true, among: all)
    #expect(choice.hiddenIDs(among: all, target: nil) == ["3"])
  }

  @Test func theTargetIsNeverHidden() {
    var choice = CalendarChoice()
    choice.show(work, false, among: all)
    #expect(choice.hiddenIDs(among: all, target: "2") == [])
    #expect(choice.hiddenIDs(among: all, target: "1") == ["2"])
  }

  @Test func staysHiddenAndChosenWhenASyncGivesNewIDs() {
    var choice = CalendarChoice()
    choice.show(work, false, among: all)
    choice.setTarget(home)
    var (newWork, newHome) = (work, home)
    (newWork.id, newHome.id) = ("20", "10")
    let synced = [newHome, newWork, days]
    #expect(choice.hiddenIDs(among: synced, target: "10") == ["20"])
    #expect(choice.target(among: synced) == newHome)
    choice.show(newWork, true, among: synced)
    #expect(choice.hiddenIDs(among: synced, target: "10") == [])
  }

  @Test func anotherOfTheSameNameIsNotTakenWhileTheIDIsThere() {
    var choice = CalendarChoice()
    let twin = CalendarChoice.Name(id: "4", title: "Work", account: "Google")
    choice.show(work, false, among: all + [twin])
    choice.setTarget(work)
    #expect(choice.hiddenIDs(among: all + [twin], target: nil) == ["2"])
    #expect(choice.target(among: all + [twin]) == work)
  }

  @Test func aTargetThatIsGoneOrCannotBeToldApartIsNotTaken() {
    var choice = CalendarChoice()
    choice.setTarget(work)
    #expect(choice.target(among: [home, days]) == nil)
    let twins = ["5", "6"].map { CalendarChoice.Name(id: $0, title: "Work", account: "Google") }
    #expect(choice.target(among: twins) == nil)
  }

  @Test func goesBackToTheIPhonesOwn() {
    var choice = CalendarChoice()
    choice.setTarget(work)
    choice.setTarget(nil)
    #expect(choice.target(among: all) == nil)
  }

  @Test func oneOfTheSameNameInAnotherAccountIsAnother() {
    var choice = CalendarChoice()
    choice.show(work, false, among: all)
    choice.setTarget(work)
    let other = CalendarChoice.Name(id: "7", title: "Work", account: "iCloud")
    #expect(choice.hiddenIDs(among: [home, other], target: nil) == [])
    #expect(choice.target(among: [home, other]) == nil)
  }

  @Test func isKnownByItsNewNameAfterASync() {
    var choice = CalendarChoice()
    choice.show(work, false, among: all)
    choice.setTarget(work)
    let renamed = CalendarChoice.Name(id: "2", title: "Job", account: "Google")
    choice.update(among: [home, renamed])
    let synced = CalendarChoice.Name(id: "20", title: "Job", account: "Google")
    #expect(choice.hiddenIDs(among: [home, synced], target: nil) == ["20"])
    #expect(choice.target(among: [home, synced]) == synced)
  }

  @Test func showsOnlyTheOneOfTwoWithTheSameName() {
    var choice = CalendarChoice()
    let twins = ["5", "6"].map { CalendarChoice.Name(id: $0, title: "Work", account: "Google") }
    for twin in twins { choice.show(twin, false, among: twins) }
    let synced = ["50", "60"].map { CalendarChoice.Name(id: $0, title: "Work", account: "Google") }
    choice.show(synced[0], true, among: synced)
    #expect(choice.hiddenIDs(among: synced, target: nil) == ["60"])
  }

  @Test func oneThatIsAwayForAWhileStaysHidden() {
    var choice = CalendarChoice()
    choice.show(work, false, among: all)
    choice.update(among: [home])
    #expect(choice.hiddenIDs(among: all, target: nil) == ["2"])
  }

  @Test func readsWhatThisBuildWrites() throws {
    let written = #"""
      {"hidden":[{"id":"2","title":"Work","account":"Google"}],"target":{"id":"1","title":"Home","account":"iCloud"}}
      """#
    var choice = CalendarChoice()
    choice.show(work, false, among: all)
    choice.setTarget(home)
    #expect(try JSONDecoder().decode(CalendarChoice.self, from: Data(written.utf8)) == choice)
    let again = try JSONDecoder().decode(CalendarChoice.self, from: JSONEncoder().encode(choice))
    #expect(again == choice)
  }
}
