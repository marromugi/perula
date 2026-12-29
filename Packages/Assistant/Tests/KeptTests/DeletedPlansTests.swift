import Foundation
import Testing

@testable import Kept

struct DeletedPlansTests {
  private let day = Date(timeIntervalSince1970: 1_800_000_000)
  private func plan(_ title: String, _ event: String?, _ answer: Arrival.Answer? = nil) -> Arrival {
    Arrival(title: title, event: event, starts: day, answer: answer)
  }
  private func deleted(_ plans: [Arrival], _ calendar: [(id: String, title: String)]) -> Set<UUID> {
    plans.deletedPlans { id in
      calendar.contains { $0.id == id }
    } between: { from, to in
      #expect(from < day && day < to)
      return calendar
    }
  }

  @Test func onlyOneThatIsGoneIsDeleted() {
    let (there, gone) = (plan("Lunch", "1"), plan("Dentist", "2"))
    #expect(deleted([there, gone], [("1", "Lunch")]) == [gone.id])
  }
  @Test func anotherPlanOfTheSameNameDoesNotStandForIt() {
    let (there, gone) = (plan("Lunch", "1"), plan("Lunch", "2"))
    #expect(deleted([there, gone], [("1", "Lunch")]) == [gone.id])
  }
  @Test func oneWithANewIdentifierIsStillThere() {
    #expect(deleted([plan("Lunch", "1")], [("9", "Lunch")]) == [])
    let other = plan("Lunch", "1")
    #expect(deleted([other], [("9", "Dinner")]) == [other.id])
  }
  @Test func whatHasNoPlanOrIsAnsweredIsLeftAlone() {
    #expect(deleted([plan("Milk", nil), plan("Lunch", "1", .yes)], []) == [])
  }
}
